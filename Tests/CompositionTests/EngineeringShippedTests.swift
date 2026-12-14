import Adornments
import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import Clipboard
import Engineering
import LanguageModels
import LineRows
import Selection
import ShippedTesting
import TestKit
import TextEditing
import Titles

// The engineering kit as shipped: the cold first minute of T1 on a new board's window (the kit turned on, its segment's
// tools, a table put down with the caret in its name, ⇧↩ beside it), and `canvas draw`'s words for its rows (lines in the
// column grammar joined by name, an enum's values, a column's type bound to the enum it names, a run again unchanged).

@MainActor private func tables(_ editor: CanvasEditor) -> [ShapeRecord<DatabaseTable>] {
    editor.document.shapes.compactMap { $0.typed(as: DatabaseTable.self) }
}

@MainActor private func changes(_ json: JSON) -> [JSON?] { json["changes"]?.arrayValue?.map { $0["did"] } ?? [] }

/// Edit › Undo as the board's window validates it now: "Undo Add Column".
@MainActor func undoTitle(_ window: NSWindow) -> String {
    let item = NSMenuItem(title: "", action: NSSelectorFromString("undo:"), keyEquivalent: "")
    _ = window.validateMenuItem(item)
    return item.title
}

extension EmptyBoardWindow {
    /// File ▸ Kits ▸ Engineering, the canvas with the keyboard after.
    func turnKitOn() throws {
        let controller = try require(board.windowControllers.first as? BoardWindowController)
        controller.runCommand(commandItem(.kit(EngineeringKit.id), title: "Engineering"))
        window.makeFirstResponder(canvas)
    }

    /// The table being edited's session, and its focused stop.
    var lineRows: LineRowsView? { canvas.descendants(LineRowsView.self).first }
}

@MainActor let engineeringShippedTests = Suite("The engineering kit, shipped", [
    test("T7, panels 1 to 3, by the keys alone: /table customers ↩, email text unique ↩, name text ↩, ↩ on the empty row, ⇧↩ beside, orders ↩; each step its Undo") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        let walk = w.walk()
        walk.press(Chord("/"))
        w.type("table customers", with: walk)
        walk.press(.return)
        let customers = try require(tables(editor).first)
        expectEqual(customers.props.columns.map(ColumnGrammar.print), ["id uuid pk"])
        expectEqual(editor.editingShapeID, customers.id, "edited")
        expectEqual(w.lineRows?.focus, .waiting, "at its empty row")
        expect(w.window.firstResponder is LineField, "the line has the keys: \(String(describing: w.window.firstResponder))")
        expectEqual(undoTitle(w.window), "Undo Add Table")
        w.type("email text unique", with: walk)
        walk.press(.return)
        expectEqual(undoTitle(w.window), "Undo Add Column")
        w.type("name text", with: walk)
        walk.press(.return)
        expectEqual(undoTitle(w.window), "Undo Add Column")
        expectEqual(tables(editor).first?.props.columns.map(ColumnGrammar.print), ["id uuid pk", "email text unique", "name text"])
        walk.press(.return)
        expectEqual(editor.editingShapeID, nil, "↩ on the empty row ends editing")
        expectEqual(editor.selectedShapeIDs, [customers.id])
        walk.press(Chord(Key.return, .shift))
        let orders = try require(tables(editor).last)
        expect(orders.id != customers.id)
        expectEqual(w.lineRows?.focus, .title, "the new table edited in its name")
        expectEqual(undoTitle(w.window), "Undo Add Table")
        w.type("orders", with: walk)
        walk.press(.return)
        expectEqual(w.lineRows?.focus, .waiting, "↩ in the name: the empty row after id")
        expectEqual(editor.document[orders.id]?[TitleProperty.self], "orders")
        expectEqual(undoTitle(w.window), "Undo Add Table", "named as it was put down: one step")
        w.type("customer_id uuid", with: walk)
        walk.press(.return)
        expectEqual(undoTitle(w.window), "Undo Add Column")
        walk.press(.escape)
        expectEqual(tables(editor).last?.props.columns.map(ColumnGrammar.print), ["id uuid pk", "customer_id uuid"])
    },
    test("a table's rules, by the keys alone: typed where the next column would be, its columns picked from the list, it goes under them; a rename is followed, and a column deleted takes it, each one Undo") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        let walk = w.walk()
        @MainActor func columns() -> [String] { tables(editor).first?.props.columns.map(ColumnGrammar.print) ?? [] }
        @MainActor func rules() -> [String] { tables(editor).first?.props.rules.map(\.text) ?? [] }
        walk.press(Chord("/"))
        w.type("table boxes", with: walk)
        walk.press(.return)
        let boxes = try require(tables(editor).first).id
        for line in ["job_id uuid", "number int", "UNIQUE (job_id, n"] {
            w.type(line, with: walk)
            if line.hasPrefix("U") { break }
            walk.press(.return)
        }
        expectEqual(w.lineRows?.field.listedOffers, ["number"], "the table's columns, but the one it names")
        walk.press(.tab)
        w.type(")", with: walk)
        walk.press(.return)
        expectEqual(rules(), ["unique (job_id, number)"])
        expectEqual(undoTitle(w.window), "Undo Add Rule")
        expectEqual(w.lineRows?.focus, .waiting, "the next line open under the columns")
        w.type("label text?", with: walk)
        walk.press(.return)
        w.type("check (number > 0)", with: walk)
        walk.press(.return)
        expectEqual(columns(), ["id uuid pk", "job_id uuid", "number int", "label text null"])
        expectEqual(rules(), ["unique (job_id, number)", "check (number > 0)"])
        walk.press(.return)
        expectEqual(editor.editingShapeID, nil, "↩ on the empty row ends editing")
        expectEqual(editor.shapeContext.geometry(of: boxes)?.bounds.height, 172, "8, four rows, 8, two rules, 12")
        let before = tables(editor).first?.props
        // Return edits it at the waiting line, ↑ ↑ to number.
        walk.press(.return)
        walk.press(.up, times: 2)
        expectEqual(w.lineRows?.focus, .row(try require(before?.columns[2].id)))
        walk.press(Chord(Key.delete, .command))
        w.type("box_number int", with: walk)
        walk.press(.down)
        expectEqual(undoTitle(w.window), "Undo Rename Column")
        expectEqual(rules(), ["unique (job_id, box_number)", "check (box_number > 0)"])
        walk.press(.up)
        walk.press(Chord(Key.delete, .command))
        walk.press(.delete)
        expectEqual(undoTitle(w.window), "Undo Delete Column and 2 Rules")
        expectEqual(rules(), [])
        try require(w.window as? BoardWindow).undo(nil)
        expectEqual(rules(), ["unique (job_id, box_number)", "check (box_number > 0)"], "one Undo, the column and its rules")
        walk.press(.escape)
        // Folded, the rules are behind the "+N ›" line with the columns no key marks.
        walk.press(Chord(Key.up, [.control, .command]))
        expectEqual(editor.shapeContext.geometry(of: boxes)?.bounds.height, 68, "id and +5")
    },
    test("Edit ▸ Undo and Redo in a line: the board's step once the line has nothing of its own; an uncommitted draft is not written back by the undo that ends editing") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        let walk = w.walk()
        walk.press(Chord("/"))
        w.type("table customers", with: walk)
        walk.press(.return)
        let id = try require(tables(editor).first).id
        let columns = { @MainActor in tables(editor).first?.props.columns.map(ColumnGrammar.print) }
        let board = try require(w.window as? BoardWindow)
        w.type("email text unique", with: walk)
        walk.press(.return)
        expectEqual(columns(), ["id uuid pk", "email text unique"])
        board.undo(nil)
        expectEqual(columns(), ["id uuid pk"], "the column's step taken back")
        expect(editor.document[id] != nil)
        expectEqual(undoTitle(w.window), "Undo Add Table", "the next step back")
        board.redo(nil)
        expectEqual(columns(), ["id uuid pk", "email text unique"], "and put again")
        // A rename, then Undo: the line shown is not written back as the editing ends.
        editor.endEditing()
        editor.beginEditing(id)
        w.window.settle()
        w.lineRows?.go(to: .row(try require(tables(editor).first?.props.columns.last?.id)))
        w.lineRows?.field.setSelectedRange(NSRange(location: 5, length: 0))
        w.type("2", with: walk)
        walk.press(.down)
        expectEqual(columns(), ["id uuid pk", "email2 text unique"])
        expectEqual(undoTitle(w.window), "Undo Rename Column")
        board.undo(nil)
        expectEqual(columns(), ["id uuid pk", "email text unique"], "the rename taken back, not written again by the line's teardown")
        board.redo(nil)
        expectEqual(columns(), ["id uuid pk", "email2 text unique"], "redo has it")
    },
    test("Redo with a draft on the line is the line's, and the line has none: Edit ▸ Redo is off, and the draft isn't written over the step it was to put back") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        let walk = w.walk()
        walk.press(Chord("/"))
        w.type("table customers", with: walk)
        walk.press(.return)
        let id = try require(tables(editor).first).id
        let columns = { @MainActor in tables(editor).first?.props.columns.map(ColumnGrammar.print) }
        let board = try require(w.window as? BoardWindow)
        w.type("email text", with: walk)
        walk.press(.return)
        expectEqual(columns(), ["id uuid pk", "email text"])
        board.undo(nil)
        expectEqual(columns(), ["id uuid pk"])
        expect(editor.canRedo, "a step to put back")
        editor.beginEditing(id)
        w.window.settle()
        w.type("name text", with: walk)
        expect(w.lineRows?.field.holdsDraft == true, "a draft on the waiting line")
        let redo = NSMenuItem(title: "", action: NSSelectorFromString("redo:"), keyEquivalent: "")
        expect(!w.window.validateMenuItem(redo), "Redo is the line's, with nothing to redo")
        board.redo(nil)
        expectEqual(w.lineRows?.field.string, "name text", "the draft is where it was")
        expectEqual(columns(), ["id uuid pk"], "and nothing was written")
        expect(editor.canRedo, "the step is still there to put back")
        // `text` typed whole, with longer types still offered: Escape closes that list, the next one ends the line.
        if w.lineRows?.field.offerList != nil { walk.press(.escape) }
        walk.press(.escape)
        expectEqual(columns(), ["id uuid pk", "name text"], "the draft is written as it ends, a step of its own")
    },
    test("the first minute by the keys (P12): a table (T1) and its columns (T2) take no more presses than clicks, typing aside") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        let walk = w.walk()
        var said: [String] = []
        @MainActor func task(_ name: String, clicks: Int, _ keys: @MainActor () -> Void) {
            let before = walk.presses.count
            keys()
            let presses = walk.presses.count - before
            said.append("\(name): \(presses) presses, \(clicks) clicks")
            expect(presses <= clicks, "\(name): \(presses) presses to \(clicks) clicks")
        }
        // By the pointer: the Table cell of the kit's strip and a click on the board, then its name typed.
        task("a table", clicks: 2) {
            walk.press(Chord("/"))
            w.type("table orders", with: walk)
            walk.press(.return)
        }
        // By the pointer: a click on the empty row, then each line typed and a click on the next.
        task("its columns", clicks: 3) {
            for line in ["customer_id uuid", "total_cents int", "placed_at timestamptz"] {
                w.type(line, with: walk)
                walk.press(.return)
            }
        }
        expectEqual(tables(editor).first?.props.columns.map(ColumnGrammar.print), ["id uuid pk", "customer_id uuid", "total_cents int", "placed_at timestamptz"],
                    "\(said)")
    },
    test("the first minute (T1): a new board has no table tool; File ▸ Kits ▸ Engineering turns its segment on; Insert ▸ Table puts one down with the caret in its name; ⇧↩ beside it, another") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor, registry = editor.registry
        let walk = w.walk()
        let table = ToolID(placing: DatabaseTable.kind)
        expect(!editor.isOn(EngineeringKit.self) && !editor.isToolEnabled(table), "off in a new file")
        let controller = try require(w.board.windowControllers.first as? BoardWindowController)
        controller.runCommand(commandItem(.kit(EngineeringKit.id), title: "Engineering"))
        expect(editor.isOn(EngineeringKit.self))
        expectEqual(registry.tools.filter { registry.kit(ofTool: $0.id) == EngineeringKit.id && editor.isToolEnabled($0.id) }.map(\.label),
                    ["Table", "Enum", "API", "Class", "Database"], "the kit's segment")
        w.window.makeFirstResponder(w.canvas)
        expect(editor.perform(.insert(table)), "Insert ▸ Engineering ▸ Table")
        w.window.settle()
        let orders = try require(tables(editor).first)
        expectEqual(editor.editingShapeID, orders.id, "the caret in its name")
        expect(w.window.firstResponder is EditingTextView, "the title field has the keys: \(String(describing: w.window.firstResponder))")
        expectEqual(orders.props.columns.map(ColumnGrammar.print), ["id uuid pk"])
        w.type("orders", with: walk)
        walk.press(.return)
        expectEqual((w.canvas.descendants(LineRowsView.self).first)?.focus, .waiting, "Return in the name: the caret on its empty row (T1, panel 2)")
        walk.press(.return)
        expectEqual(editor.editingShapeID, nil, "Return on the empty row ends it")
        expectEqual(editor.document[orders.id]?[TitleProperty.self], "orders")
        expectEqual(editor.undoHistory.undoName, "Add Table", "put down and named: one step")
        expectEqual(editor.selectedShapeIDs, [orders.id])
        expectEqual(editor.menuTitle(of: .insertBeside), "New Table Beside")
        walk.press(Chord(Key.return, .shift))
        let beside = try require(tables(editor).last)
        expect(beside.id != orders.id)
        expectEqual(editor.editingShapeID, beside.id, "its name typed at once")
        w.type("payments", with: walk)
        walk.press(.escape)
        expectEqual(editor.document[beside.id]?[TitleProperty.self], "payments")
        let a = try require(editor.shapeContext.geometry(of: orders.id)?.bounds), b = try require(editor.shapeContext.geometry(of: beside.id)?.bounds)
        expect(!a.intersects(b) && b.minX > a.maxX, "beside it, to its right: \(a) \(b)")
        expectEqual(editor.undoHistory.undoName, "Add Table")
    },
    test("columns: takes lines in the column grammar, joined by name: a statement names what it changes, the rest stay, and a run again is unchanged") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        let first = try drawnInProcess(#"table "orders" columns: "id uuid pk\ncustomer_id uuid\nplaced_at timestamptz?""#, on: editor)
        expectEqual(changes(first), ["created"])
        let made = try require(tables(editor).first)
        expectEqual(made.props.columns.map(ColumnGrammar.print), ["id uuid pk", "customer_id uuid", "placed_at timestamptz null"])
        expectEqual(editor.shapeContext.geometry(of: made.id)?.bounds.height, 92, "as tall as its rows")
        let ids = made.props.columns.map(\.id)
        expectEqual(changes(try drawnInProcess(#"table "orders" columns: "id uuid pk\ncustomer_id uuid\nplaced_at timestamptz?""#, on: editor)), ["unchanged"])
        _ = try drawnInProcess(#"table "orders" columns: "customer_id uuid unique\ntotal_cents int""#, on: editor)
        let changed = try require(tables(editor).first)
        expectEqual(changed.props.columns.map(ColumnGrammar.print), ["id uuid pk", "customer_id uuid unique", "total_cents int", "placed_at timestamptz null"],
                    "total_cents after customer_id, the column written before it")
        expectEqual(changed.props.columns.filter { $0.name != "total_cents" }.map(\.id), ids, "the columns it had keep their ids")
    },
    test("columns: a line that says a table's rule is the table's rule, as SQL writes it; a foreign key is no column, and words of a line nothing reads are said once") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        @MainActor func said(_ script: String) throws -> [String] { try drawnInProcess(script, on: editor)["warnings"]?.arrayValue?.compactMap { $0["message"]?.stringValue } ?? [] }
        let script = #"table "t" columns: "id uuid pk\ncheck boolean\nunique (id, check)\nprimary key (id)\nforeign key (id) references u (id)\ncheck (id > 0)\nconstraint c unique(id)\ncustomer_id uuid references customers(id)""#
        let key = #""t": columns: "foreign key (id) references u (id)" isn't a column and isn't read (write → table.column on its column's line)"#
        let first = try said(script)
        expectEqual(tables(editor).first?.props.columns.map(ColumnGrammar.print),
                    ["id uuid unique pk", "check boolean", "customer_id uuid references customers(id)"], "a column called check stays; no rule is one")
        expectEqual(tables(editor).first?.props.rules.map(\.text), ["unique (id, check)", "check (id > 0)"])
        expectEqual(first, [key, #""t": columns: customer_id: "references customers(id)" isn't read (a key is → table.column)"#])
        expectEqual(changes(try drawnInProcess(script, on: editor)), ["unchanged"])
        expectEqual(try said(script), [], "a script run again says nothing")
        expectEqual(try said(script.replacingOccurrences(of: #"table "t""#, with: #"table "t" size: 500x"#)), [], "nor does one that changes the table and not its columns")
        expectEqual(try said(#"table "t" columns: "customer_id uuid references customers(id)\nnote text on delete cascade""#),
                    [#""t": columns: note: "on delete cascade" isn't read (a JSON item says it: onDelete, onUpdate)"#], "a line more: its own words, not the column's that holds its own")
    },
    test("rules: takes lines or JSON, joined by what each says; with lines of columns: that say one; what says no rule is refused; a column deleted takes its rules, said; one is deleted by what it says") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        @MainActor func rules() -> [String] { tables(editor).first?.props.rules.map(\.text) ?? [] }
        @MainActor func said(_ drawn: JSON) -> [String] { drawn["warnings"]?.arrayValue?.compactMap { $0["message"]?.stringValue } ?? [] }
        let script = #"table "jobs" columns: "id uuid pk\nroom text\nnumber int\nUNIQUE (room, number),\nCHECK (\n  number > 0\n)" rules: "check (room <> '')""#
        expectEqual(changes(try drawnInProcess(script, on: editor)), ["created"])
        expectEqual(rules(), ["check (room <> '')", "unique (room, number)", "check (number > 0)"])
        let made = try require(tables(editor).first)
        expectEqual(editor.shapeContext.geometry(of: made.id)?.bounds.height, 172, "8, three rows, 8, three rows, 12")
        expectEqual(changes(try drawnInProcess(script, on: editor)), ["unchanged"])
        let more = try drawnInProcess(#"table "jobs" rules: [{"text": "Check (number>0)"}, "unique (room)", "exclude using gist (room with =)"]"#, on: editor)
        expectEqual(changes(more), ["updated"])
        expectEqual(rules(), ["check (room <> '')", "unique (room, number)", "check (number > 0)", "check (number>0)", "exclude using gist (room with =)"])
        expectEqual(tables(editor).first?.props.columns.map(ColumnGrammar.print), ["id uuid pk", "room text unique", "number int"], "unique (room) is the column's own")
        expectEqual(tables(editor).first?.props.rules.prefix(3).map(\.id), made.props.rules.map(\.id))
        let mixed = said(try drawnInProcess(#"table "jobs" columns: "total int\ncheck (total > 0)" rules: ["check (total < 9)"]"#, on: editor))
        expectEqual(mixed, [#""jobs": columns: "check (total > 0)" isn't a column and isn't read (write it in rules:, with the others)"#], "words can't join JSON")
        expectEqual(rules().last, "check (total < 9)")
        let refused = try refusedInProcess(#"table "jobs" rules: "total int""#, on: editor)
        expectEqual(refused.reason, "invalid_value")
        expectEqual(refused.message, #""jobs": rules: "total int" isn't a rule"#)
        expectEqual(refused.hint, "a rule is unique (a, b), check (…) or exclude …; a column goes in columns:")
        let key = try refusedInProcess(#"table "jobs" rules: ["foreign key (room) references rooms (id)"]"#, on: editor)
        expectEqual(key.hint, "a key is → table.column on its column's line, in columns:")
        let steps = editor.undoHistory.undoName
        let gone = try drawnInProcess(#"delete "jobs".number"#, on: editor)
        expectEqual(rules(), ["check (room <> '')", "exclude using gist (room with =)", "check (total < 9)"])
        expectEqual(said(gone), [#""jobs": its rule "unique (room, number)" went with "number""#, #""jobs": its rule "check (number > 0)" went with "number""#,
                                 #""jobs": its rule "check (number>0)" went with "number""#])
        expectEqual(editor.undoHistory.undoName, steps)
        editor.undo()
        expectEqual(rules().count, 6, "one Undo brings them back with the column")
        // Deleted on an earlier line than one that writes the table's rows: the rules go with it all the same, and what's written stays.
        let both = try drawnInProcess(#"delete "jobs".number\#ntable "jobs" columns: "label text\ncheck (label <> '')""#, on: editor)
        expectEqual(tables(editor).first?.props.columns.map(\.name), ["id", "room", "total", "label"])
        expectEqual(rules(), ["check (room <> '')", "exclude using gist (room with =)", "check (total < 9)", "check (label <> '')"])
        expectEqual(said(both).count, 3, "each rule that went: \(said(both))")
        editor.undo()
        _ = try drawnInProcess(#"delete "jobs".number\#ntable "jobs" rules: "check (total > 1)""#, on: editor)
        expectEqual(rules(), ["check (room <> '')", "exclude using gist (room with =)", "check (total < 9)", "check (total > 1)"])
        editor.undo()
        let one = try drawnInProcess(#"delete "jobs"."unique (room, number)""#, on: editor)
        expectEqual(changes(one), ["updated"])
        expectEqual(said(one), [])
        expectEqual(rules(), ["check (room <> '')", "check (number > 0)", "check (number>0)", "exclude using gist (room with =)", "check (total < 9)"])
        let unknown = try refusedInProcess(#"delete "jobs"."unique (room)""#, on: editor)
        expectEqual(unknown.reason, "unknown_row")
        let edge = try refusedInProcess(#"table "rooms"\#nedge "jobs"."check (number > 0)" -> "rooms".id"#, on: editor)
        expectEqual(edge.reason, "cannot_connect")
    },
    test("columns: a comma a line ends with, as SQL's do, is no part of its type") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        let said = try drawnInProcess(#"table "t" columns: "id uuid primary key,\nprice numeric(10,2), \nname text""#, on: editor)
        expectEqual(tables(editor).first?.props.columns.map(ColumnGrammar.print), ["id uuid pk", "price numeric(10,2)", "name text"])
        expectEqual(said["warnings"]?.arrayValue?.count ?? 0, 0, String(describing: said["warnings"]))
    },
    test("columns: a column written first goes before the first held one the statement writes after it, its key kept; a key's line over a deleted row says what to do (G21)") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"table "jobs"\#ntable "a" below "jobs" columns: "job_id uuid → jobs.id\nday date""#, on: editor)
        let keys = { editor.document.shapes.filter { $0.kind == Arrow.kind }.count }
        let before = keys()
        let ids = try require(tables(editor).first { editor.document[$0.id]?[TitleProperty.self] == "a" }).props.columns.map(\.id)
        let again = #"table "a" columns: "id uuid pk\njob_id uuid → jobs.id\nday date""#
        _ = try drawnInProcess(again, on: editor)
        let a = try require(tables(editor).first { editor.document[$0.id]?[TitleProperty.self] == "a" })
        expectEqual(a.props.columns.map(\.name), ["id", "job_id", "day"])
        expectEqual(a.props.columns.dropFirst().map(\.id), ids, "what it had keeps its ids")
        expectEqual(keys(), before, "its key is the one arrow")
        expect(changes(try drawnInProcess(again, on: editor)).allSatisfy { $0 == "unchanged" }, "run again, nothing changes")
        let refused = try refusedInProcess(#"table "a" columns: "job_id uuid → jobs.id"\#ndelete "a".job_id"#, on: editor)
        expectEqual(refused.hint, "leave the delete out, or the key on this line")
    },
    test("columns: a column deleted on an earlier line and written again is a new column in the place the script writes it, with its one key (G21)") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"table "jobs"\#ntable "a" below "jobs" columns: "job_id uuid → jobs.id\nday date""#, on: editor)
        @MainActor func a() throws -> ShapeRecord<DatabaseTable> { try require(tables(editor).first { editor.document[$0.id]?[TitleProperty.self] == "a" }) }
        let arrows = { editor.document.shapes.filter { $0.kind == Arrow.kind }.count }
        let old = try a().props.columns.map(\.id)
        let made = try drawnInProcess(#"delete "a".job_id\#ntable "a" columns: "id uuid pk\njob_id uuid → jobs.id\nday date""#, on: editor)
        expectEqual(try a().props.columns.map(\.name), ["id", "job_id", "day"])
        expect(!old.contains(try a().props.columns[1].id), "the column is new")
        expectEqual(old[1], try a().props.columns[2].id, "what it didn't delete keeps its id")
        expectEqual(arrows(), 1, "one key, the new column's")
        expect(changes(made).contains("connected"), "\(changes(made))")
        let text = #"delete "a".day\#ndelete "a".id\#ntable "a" columns: "day date\nid uuid""#
        _ = try drawnInProcess(text, on: editor)
        expectEqual(try a().props.columns.map(\.name), ["job_id", "day", "id"])
        expectEqual(arrows(), 1)
        // As a query gives it, its id and all.
        let held = try a().props.columns[0].id
        _ = try drawnInProcess(#"delete "a".job_id\#ntable "a" columns: [{"id": "\#(held)", "name": "job_id", "type": "bigint"}]\#nedge "a".job_id -> "jobs".id"#, on: editor)
        expectEqual(try a().props.columns.map(\.name), ["day", "id", "job_id"])
        expect(try a().props.columns[2].id != held, "a new row")
        expectEqual(arrows(), 1)
    },
    test("a shape placed below a table that loses rows in the same script is placed by the table's height after, as when the script restates the table (E3)") {
        @MainActor func top(_ script: String) throws -> CGFloat {
            let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
            editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
            _ = try drawnInProcess(#"table "t" columns: "id uuid pk\na text\nb text\nc text""#, on: editor)
            _ = try drawnInProcess(script, on: editor)
            return try require(editor.document.shapes.first { $0[TitleProperty.self] == "N" }?.box).minY
        }
        let deletes = "delete \"t\".b\ndelete \"t\".c\nsticky-note \"N\" below \"t\" text: \"under it\""
        expectEqual(try top(deletes), try top("table \"t\" columns: \"id uuid pk\\na text\"\n" + deletes))
    },
    test("columns: as JSON items names only the members it gives: a restated column keeps the rest and its on delete unless one is given, and no two rows share an id") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"table "orders" columns: "id uuid pk\nemail text unique\ncustomer_id uuid""#, on: editor)
        let made = try require(tables(editor).first)
        let held = made.props.columns
        _ = try drawnInProcess(#"table "orders" columns: [{"name":"customer_id","onDelete":"cascade"}]"#, on: editor)
        _ = try drawnInProcess(#"table "orders" columns: [{"name":"email","nullable":true}]"#, on: editor)
        var columns = try require(tables(editor).first).props.columns
        expectEqual(columns.map(\.id), held.map(\.id), "no row new or lost")
        expectEqual(columns[1].type, TypeRef("text"), "a member it leaves out stays")
        expect(columns[1].unique && columns[1].nullable, "unique stays, null is added")
        expectEqual(columns[2].onDelete, "cascade", "an on delete it gives is kept")
        _ = try drawnInProcess(#"table "orders" columns: "customer_id uuid""#, on: editor)
        columns = try require(tables(editor).first).props.columns
        expectEqual(columns[2].onDelete, "cascade", "a line says none of it, so it stays")
        let taken = held[0].id.description
        _ = try drawnInProcess(#"table "orders" columns: [{"id":"\#(taken)","name":"a"},{"id":"\#(taken)","name":"b"}]"#, on: editor)
        columns = try require(tables(editor).first).props.columns
        expectEqual(columns.map(\.name), ["id", "email", "customer_id", "a", "b"])
        expectEqual(Set(columns.map(\.id)).count, 5, "an id a row has already is given a new one")
        expectEqual(columns[0].id, held[0].id)
    },
    test("columns: as JSON items takes a type as its words, a string as an endpoint's body is, or the object a column holds, and binds an enum it names") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"enum-type "order_status" values: "pending\npaid""#, on: editor)
        let status = try require(editor.document.shapes.first { $0.kind == DatabaseEnum.kind }).id
        _ = try drawnInProcess(#"table "orders" below "order_status" columns: [{"name": "id", "type": "uuid", "primaryKey": true}, {"name": "status", "type": "order_status"}, {"name": "placed_at", "type": {"words": "timestamptz"}, "nullable": true}]"#, on: editor)
        let columns = try require(tables(editor).first).props.columns
        expectEqual(columns.map(ColumnGrammar.print), ["id uuid pk", "status order_status", "placed_at timestamptz null"])
        expectEqual(columns[1].type.shape, status, "a type that names an enum is bound to it, as a line's is")
        expectEqual(changes(try drawnInProcess(#"table "orders" columns: [{"name": "status", "type": "order_status"}]"#, on: editor)), ["unchanged"])
        // The words are read before the schema checks, so the schema still refuses what is neither: a misspelt member, a type that is no words.
        let held = editor.document
        for script in [#"table "orders" columns: [{"name": "x", "tpye": "uuid"}]"#, #"table "orders" columns: [{"name": "x", "type": 5}]"#,
                       #"table "orders" columns: [{"name": "x", "type": ["uuid"]}]"#] {
            let refused = try refusedInProcess(script, on: editor)
            expectEqual(refused.reason, "invalid_value", "\(script): \(refused)")
            expectEqual(editor.document, held, "\(script) changed nothing")
        }
    },
    test("an enum draw makes is as wide as its name reads in its pill down to 50%, as its values (UX walk 5 paste-5-1)") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"enum-type "payment_method" values: "card\ncash""#, on: editor)
        let methods = try require(editor.document.shapes.first { $0.kind == DatabaseEnum.kind })
        let pill = editor.adornmentLeastWidth(of: methods)
        let width = try require(methods.box).width
        expect(pill > 0 && width * KitStyle.roomKeptZoom >= pill - 0.5, "the name reads whole at 50%: \(width), the pill \(pill)")
        expectEqual(changes(try drawnInProcess(#"enum-type "payment_method" values: "card\ncash""#, on: editor)), ["unchanged"], "drawn again, as it is")
    },
    test("an API draw makes is as wide as its rows read whole, and one given a size keeps it (G26)") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        let rows = #"endpoints: "POST /repositories (name, git_url, default_branch, budget_cents) → repository\nPOST /repositories/{id}/goals (title) → goal""#
        _ = try drawnInProcess("api \"People API\" \(rows)", on: editor)
        let people = try require(editor.document.shapes.first { $0.kind == API.kind })
        let width = try require(people.box).width
        expect(width > 420 && width <= 760, "wide enough to read both rows whole: \(width)")
        expectEqual(changes(try drawnInProcess("api \"People API\" \(rows)", on: editor)), ["unchanged"], "drawn again, as it is")
        _ = try drawnInProcess("api \"Narrow\" below \"People API\" size: 300x \(rows)", on: editor)
        let narrow = try require(editor.document.shapes.first { $0.kind == API.kind && $0.id != people.id })
        expectEqual(try require(narrow.box).width, 300, "a size of its own stays")
    },
    test("an API in a frame that gains rows is widened as far as the frame has room, never over its side (G26)") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"frame "F" size: 560x600"#, on: editor)
        _ = try drawnInProcess(#"api "A" in "F" endpoints: "GET /a""#, on: editor)
        let ids = try ["F", "A"].map { title in try require(editor.document.shapes.first { $0[TitleProperty.self] == title }?.id) }
        let gained = try drawnInProcess(#"api "A" endpoints: "GET /a\nPOST /repositories (name, git_url, default_branch, budget_cents, more_things) → repository""#, on: editor)
        let boxes = try ids.map { try require(editor.document[$0]?.box) }
        expectEqual(boxes[1].maxX, boxes[0].maxX - Settlement.gap)
        expectEqual(editor.holder(of: ids[1]), ids[0])
        expectEqual(gained["warnings"]?.arrayValue?.count ?? 0, 0, String(describing: gained["warnings"]))
    },
    test("a table that gains a long row where it stands is widened up to what is beside it, and whole once that has gone") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess("table \"orders\" columns: \"id uuid pk\"\nsticky-note \"Beside\" right of \"orders\" (gap: 60)\nsticky-note \"Over\" above \"Beside\" (gap: 200)", on: editor)
        @MainActor func box(_ title: String) throws -> CGRect { try require(editor.document.shapes.first { $0[TitleProperty.self] == title }?.box) }
        let before = try box("orders"), long = "id uuid pk\\nwhere_the_courier_left_the_parcel_last_time text default 'with the neighbour at number nine'"
        let gained = try drawnInProcess("table \"orders\" columns: \"\(long)\"", on: editor)
        let stopped = try box("orders")
        expectEqual(stopped.maxX, try box("Beside").minX - Settlement.gap)
        expect(stopped.width > before.width, "wider than it was: \(stopped)")
        expectEqual(gained["warnings"]?.arrayValue?.count ?? 0, 0, String(describing: gained["warnings"]))
        expectEqual(changes(try drawnInProcess("table \"orders\" columns: \"\(long)\"", on: editor)), ["unchanged"], "drawn again, as it is")
        _ = try drawnInProcess("delete \"Beside\"\ntable \"orders\" columns: \"\(long)\\nnote text\"", on: editor)
        let whole = try box("orders")
        expect(whole.maxX > before.maxX + 60, "whole, over where the note was: \(whole)")
    },
    test("a database a script draws holds the tables it puts in it, on either line, in one run (G34)") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        let result = try drawnInProcess("database \"D\" size: 640x400\ntable \"t\" in \"D\" columns: \"id uuid pk\"", on: editor)
        expectEqual(changes(result), ["created", "created"])
        let database = try require(editor.document.shapes.first { $0.kind == Database.kind })
        let table = try require(editor.document.shapes.first { $0.kind == DatabaseTable.kind })
        expectEqual(editor.holder(of: table.id), database.id)
        expect(try require(database.box).contains(try require(table.box)), "inside it: \(String(describing: table.box)) in \(String(describing: database.box))")
        let later = try drawnInProcess("table \"u\" in \"E\"\ndatabase \"E\" right of \"D\" size: 640x400", on: editor)
        expectEqual(changes(later), ["created", "created"])
        let other = try require(editor.document.shapes.first { $0[TitleProperty.self] == "u" })
        expectEqual(editor.holder(of: other.id).flatMap { editor.document[$0]?.kind }, Database.kind, "the database a later line draws")
    },
    test("notes added to a frame that holds one go on after it, and no push is said of them (G37)") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"frame "Ours" size: 460x1300"#, on: editor)
        _ = try drawnInProcess(#"sticky-note "Buyer's app" in "Ours" size: 300x100"#, on: editor)
        let added = try drawnInProcess("sticky-note \"POST /orders\" in \"Ours\" size: 300x100\nsticky-note \"POST /refunds\" in \"Ours\" size: 300x100\nsticky-note \"Pickup\" in \"Ours\" size: 300x100", on: editor)
        expectEqual(changes(added), ["created", "created", "created"])
        let boxes = try ["Buyer's app", "POST /orders", "POST /refunds", "Pickup"].map { title in try require(editor.document.shapes.first { $0[TitleProperty.self] == title }?.box) }
        for (above, below) in zip(boxes, boxes.dropFirst()) { expect(below.minY >= above.maxY, "down the frame: \(boxes)") }
        expect(!String(describing: added).contains("pushed"), "no push said: \(added)")
    },
    test("a frame or database too small for what the script puts in it says the size that holds all of it, and the line to write (G29)") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"frame "Ours" size: 460x600"#, on: editor)
        let notes = ["a", "b", "c"].map { "sticky-note \"\($0)\" in \"Ours\"" }.joined(separator: "\n")
        let refused = try refusedInProcess(notes, on: editor)
        expectEqual(refused.reason, "no_room")
        expectEqual(refused.message, #"the 3 shapes in "Ours" need it to be 808 tall, and it's 600"#)
        expectEqual(refused.hint, #"frame "Ours" size: 460x808"#)
        let line = try require(refused.hint)
        expectEqual(changes(try drawnInProcess(line + "\n" + notes, on: editor)), ["resized", "created", "created", "created"], "the line it says draws them")
        // A database drawn in the same script: its line says where the size goes.
        let tables = (1...4).map { "table \"t\($0)\" in \"D\" columns: \"id uuid pk\"" }.joined(separator: "\n")
        let database = try refusedInProcess("database \"D\" right of \"Ours\" size: 640x300\n" + tables, on: editor)
        expectEqual(database.reason, "no_room")
        expect(database.hint?.hasPrefix(#"database "D" size: 640x"#) == true, String(describing: database.hint))
    },
    test("delete takes a row of any kind that has them: an enum's value and an API's endpoint, by its whole name, its arrows with it") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"""
            enum-type "order_status" values: "pending\npaid\nrefunded"
            table "refunds" right of "order_status" columns: "id uuid pk"
            api "orders API" below "order_status" endpoints: "/orders\nGET /orders/{id}\nPOST /orders/{id}/refunds\nGET /health"
            edge "orders API"."POST /orders/{id}/refunds" -> "refunds" channel: writes
            """#, on: editor)
        let deleted = try drawnInProcess(#"""
            delete "order_status".pending
            delete "orders API"."POST /orders/{id}/refunds"
            """#, on: editor)
        let values = try require(editor.document.shapes.first { $0.kind == DatabaseEnum.kind }?.typed(as: DatabaseEnum.self)).props.values
        expectEqual(values.map(\.text), ["paid", "refunded"])
        let api = try require(editor.document.shapes.first { $0.kind == API.kind })
        expectEqual(editor.registry.parts(of: api)?.map(\.name), ["GET /health", "/orders", "GET /orders/{id}"], "the endpoint under its header, by its whole name")
        expect(!editor.document.shapes.contains { $0.kind.rawValue == "arrow" }, "its write went with it")
        expectEqual(changes(deleted), ["updated", "updated", "deleted"], "the enum, the API, and the arrow said")
        // None of that name: nothing to delete.
        do {
            _ = try drawnInProcess(#"delete "orders API"."GET /nowhere""#, on: editor)
            expect(false, "a row it hasn't is refused")
        } catch {
            expect(String(describing: error).contains(#"has no row called "GET /nowhere""#), String(describing: error))
        }
    },
    test("values: as JSON items are joined by text, and a new value's repeated id is given a fresh one") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"enum-type "order_status" values: "pending\npaid""#, on: editor)
        let status = try require(editor.document.shapes.first { $0.kind == DatabaseEnum.kind })
        let held = try require(status.typed(as: DatabaseEnum.self)).props.values
        let taken = held[0].id.description
        _ = try drawnInProcess(#"enum-type "order_status" values: [{"text":"paid"},{"id":"\#(taken)","text":"void"},{"text":"lost"}]"#, on: editor)
        let values = try require(editor.document[status.id]?.typed(as: DatabaseEnum.self)).props.values
        expectEqual(values.map(\.text), ["pending", "paid", "void", "lost"])
        expectEqual(Array(values.prefix(2)).map(\.id), held.map(\.id))
        expectEqual(Set(values.map(\.id)).count, 4)
    },
    test("a column's type that two enums are called is refused, not left as words; one that names no enum, or a table, stays words") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"enum-type "order_status" values: "paid""#, on: editor)
        let first = try require(editor.document.shapes.first { $0.kind == DatabaseEnum.kind })
        var second = ShapeRecord(DatabaseEnum(frame: CGRect(x: 2000, y: 0, width: 200, height: 44), values: []))
        second[TitleProperty.self] = "order_status"
        editor.transact { $0.insert(second) }
        expect(first.id != second.id)
        let refusal = try refusedInProcess(#"table "orders" columns: "id uuid pk\nstatus order_status""#, on: editor)
        expectEqual(refusal.reason, "ambiguous_title")
        expect(tables(editor).isEmpty, "nothing was drawn")
        _ = try drawnInProcess(#"table "orders" columns: "id uuid pk\nname varchar(20)""#, on: editor)
        expectEqual(try require(tables(editor).first).props.columns.last?.type, TypeRef("varchar(20)"))
    },
    test("values: an enum's values a line each; a column whose type is the enum's title is bound to it, and its pill says its name") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"enum-type "order_status" values: "pending\npaid\nrefunded""#, on: editor)
        let status = try require(editor.document.shapes.first { $0.kind == DatabaseEnum.kind })
        expectEqual(status.typed(as: DatabaseEnum.self)?.props.values.map(\.text), ["pending", "paid", "refunded"])
        _ = try drawnInProcess(#"table "orders" right of "order_status" columns: "id uuid pk\nstatus order_status""#, on: editor)
        let orders = try require(tables(editor).first)
        expectEqual(orders.props.columns.last?.type, TypeRef("order_status", shape: status.id))
        expectEqual(orders.props.columns.first?.type, TypeRef("uuid"), "a type of SQL's own names nothing")
        expectEqual(changes(try drawnInProcess(#"enum-type "order_status" values: "paid\nvoid""#, on: editor)), ["updated"],
                    "its box grew a row, as a note's does with its text")
        expectEqual(editor.document[status.id]?.typed(as: DatabaseEnum.self)?.props.values.map(\.text), ["pending", "paid", "void", "refunded"],
                    "void after paid, the value written before it")
    },
    test("Create Database is beside Create Frame in a table's menu, after what turns a shape into another, before Cut") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        editor.turn(EngineeringKit.self, on: true)
        _ = try drawnInProcess(#"table "orders" columns: "id uuid pk\nname text""#, on: editor)
        let table = try require(tables(editor).first)
        editor.selectedShapeIDs = [table.id]
        let frame = try require(editor.shapeContext.geometry(of: table.id)?.bounds)
        let menu = try require(editor.menu(for: PointerEvent(location: CGPoint(x: frame.midX, y: frame.midY), timestamp: 0, modifiers: [])))
        let outline = menu.outline
        let database = try require(outline.firstIndex(of: "Create Database")), frameItem = try require(outline.firstIndex(of: "Create Frame")), cut = try require(outline.firstIndex(of: "Cut"))
        expect(frameItem < database && database < cut, "\(outline)")
    },
    test("a copy of a table keeps its columns' ids, and one of an enum its values'; a column's enum, copied with it, is the copy's") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"enum-type "order_status" values: "pending\npaid""#, on: editor)
        _ = try drawnInProcess(#"table "orders" right of "order_status" columns: "id uuid pk\nstatus order_status""#, on: editor)
        let status = try require(editor.document.shapes.first { $0.kind == DatabaseEnum.kind })
        let orders = try require(tables(editor).first)
        let copies = editor.duplicate([orders.id, status.id])
        expectEqual(copies.count, 2)
        let copiedTable = try require(copies.compactMap { editor.document[$0]?.typed(as: DatabaseTable.self) }.first)
        let copiedEnum = try require(copies.compactMap { editor.document[$0]?.typed(as: DatabaseEnum.self) }.first)
        expect(copiedTable.id != orders.id && copiedEnum.id != status.id, "new shapes")
        expectEqual(copiedTable.props.columns.map(\.id), orders.props.columns.map(\.id), "the same parts' ids")
        expectEqual(copiedEnum.props.values.map(\.id), try require(status.typed(as: DatabaseEnum.self)).props.values.map(\.id))
        expectEqual(copiedTable.props.columns.last?.type.shape, copiedEnum.id, "its type names the enum copied with it")
    },
    test("a table drawn with no columns: has the starter's one, id uuid pk, as the tool puts one down") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"table "plain""#, on: editor)
        let made = try require(tables(editor).first)
        expectEqual(made.props.columns.map(ColumnGrammar.print), ["id uuid pk"])
        expectEqual(editor.shapeContext.geometry(of: made.id)?.bounds.height, 44)
    },
    test("a database drawn with room holds the tables drawn in it, and the query that names it finds them") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"database "shop" size: 900x400"#, on: editor)
        _ = try drawnInProcess(#"table "products" in "shop" columns: "id uuid pk\nsku text unique""#, on: editor)
        let shop = try require(editor.document.shapes.first { $0.kind == Database.kind })
        expectEqual(tables(editor).first.flatMap { editor.document[$0.id]?.container }, shop.id)
    },
    test("tables of different heights placed side by side in a database draw: the taller is slid down to the database's inset and said, not refused, as in a frame") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        _ = try drawnInProcess(#"database "shop" size: 1400x900"#, on: editor)
        let shop = try require(editor.document.shapes.first { $0.kind == Database.kind })
        let box = try require(shop.box)
        let script = #"""
            table "users" in "shop" columns: "id uuid pk"
            table "orders" in "shop" right of "users" columns: "id uuid pk\nuser_id uuid\ntotal int\nplaced_at timestamp\nstatus text\nnote text\nshipped_at timestamp\nsku text"
            """#
        let result = try drawnInProcess(script, on: editor)
        let users = try require(tables(editor).first { editor.document[$0.id]?[TitleProperty.self] == "users" }), orders = try require(tables(editor).first { editor.document[$0.id]?[TitleProperty.self] == "orders" })
        let usersBox = try require(editor.document[users.id]?.box), ordersBox = try require(editor.document[orders.id]?.box)
        expect(ordersBox.height > usersBox.height, "taller")
        expectEqual(usersBox.minY, box.minY + 40)
        expectEqual(ordersBox.minY, box.minY + 40, "slid down to the inset")
        expect(ordersBox.minX > usersBox.maxX)
        expectEqual(result["warnings"]?.arrayValue?.compactMap { $0["message"]?.stringValue }, [#""orders" was slid down to stay inside "shop""#])
        expectEqual([users.id, orders.id].map { editor.document[$0]?.container }, [shop.id, shop.id])
    },
])
