import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import Colors
import Engineering
import Find
import Keyboard
import LanguageModels
import LineRows
import Mentions
import Palette
import Selection
import ShippedTesting
import SlashCommands
import StickyNotes
import TestKit
import Titles
import Types
import Validation

// The kit's type, shipped, among the types of a file: written down by the keys, made from a method's words, drawn and drawn again by
// `canvas draw`, its fields and its JSON Schema saying one thing whoever writes either, a note one of it, found, and marked as a change.

@MainActor private func editor(_ script: String) throws -> CanvasEditor {
    let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
    editor.viewportDidResize(to: CGSize(width: 1800, height: 1200))
    _ = try drawnInProcess(script, on: editor)
    return editor
}

@MainActor private func shape(_ editor: CanvasEditor, _ title: String) throws -> AnyShapeRecord {
    try require(editor.document.shapes.first { $0[TitleProperty.self] == title }, title)
}

@MainActor private func fields(_ editor: CanvasEditor, _ title: String) throws -> [String] {
    try require(try shape(editor, title).typed(as: TypeCard.self), "\(title) is no type card").props.fields.map(FieldGrammar.written)
}

@MainActor private func schema(_ editor: CanvasEditor, _ title: String) throws -> SchemaValue {
    SchemaValue(try JSONReader.read(try require(try shape(editor, title)[TypeSchemaProperty.self]).text))
}

/// What a script did, a statement each.
@MainActor private func did(_ script: String, on editor: CanvasEditor) throws -> [String] {
    try drawnInProcess(script, on: editor)["changes"]?.arrayValue?.compactMap { $0["did"]?.stringValue } ?? []
}

private func json(_ text: String) throws -> SchemaValue { SchemaValue(try JSONReader.read(text)) }

@MainActor let typeCardShippedTests = Suite("Types of the kit, shipped", [
    test("written down by the keys: /type Order ↩, a field a line with its type after it, a field of a field after a dot; its schema is what they say, and each line is one step") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        let walk = w.walk()
        walk.press(Chord("/"))
        w.type("interface Order", with: walk)
        walk.press(.return)
        w.window.settle()
        expectEqual(undoTitle(w.window), "Undo Add Type")
        expectEqual(editor.editingShapeID, try shape(editor, "Order").id, "in its first row")
        for line in ["id: uuid", "total number >= 0 = 0", "address? object", ".city string", ".zip? string", "status \"open\" | \"paid\""] {
            w.type(line, with: walk)
            walk.press(.return)
        }
        walk.press(.escape)
        walk.press(.escape)
        expectEqual(try fields(editor, "Order"), ["id uuid", "total number ≥ 0 = 0", "address? object", "address.city string", "address.zip? string", "status \"open\" | \"paid\""])
        expectEqual(try schema(editor, "Order"), try json(#"""
        {"type": "object", "properties": {
          "id": {"type": "string", "format": "uuid"}, "total": {"type": "number", "minimum": 0, "default": 0},
          "address": {"type": "object", "properties": {"city": {"type": "string"}, "zip": {"type": "string"}}, "required": ["city"]},
          "status": {"type": "string", "enum": ["open", "paid"]}},
         "required": ["id", "total", "status"]}
        """#))
        expectEqual(undoTitle(w.window), "Undo Add Field")
        editor.undo()
        expectEqual(try fields(editor, "Order").count, 5)
        expectEqual(try schema(editor, "Order")["properties"]?["status"], nil, "both back in the one step")
    },
    test("a parent renamed on its line takes the fields under it along, a field under it is typed by its own name, and a parent deleted takes them") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"data-type "Order" fields: "address object\n.city string\n.zip? string\ntotal number""#)
        let walk = w.walk(), id = try shape(editor, "Order").id
        try w.editMethod("Order", "address")
        expectEqual(editor.editingShapeID, id)
        w.line?.selectAll(nil)
        w.type("place object", with: walk)
        walk.press(.tab)
        expectEqual(w.line?.string, "city string", "by its own name, where it stands")
        w.line?.selectAll(nil)
        w.type("town string", with: walk)
        walk.press(.escape)
        walk.press(.escape)
        expectEqual(try fields(editor, "Order"), ["place object", "place.town string", "place.zip? string", "total number"])
        expectEqual(try schema(editor, "Order")["properties"]?["place"]?["properties"]?.members?.map(\.key), ["town", "zip"])
        _ = try drawnInProcess(#"delete "Order".place"#, on: editor)
        expectEqual(try fields(editor, "Order"), ["total number"])
    },
    test("New type from a method's words is the kit's card beside its class, in the one blue every type's name is in, one step") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"class "RefundsService" methods: "create""#)
        let walk = w.walk()
        try w.editMethod("RefundsService", "create")
        w.type("(order: NewRefund", with: walk)
        walk.press(.down)
        walk.press(.return)
        w.window.settle()
        let made = try shape(editor, "NewRefund")
        expectEqual(made.kind, TypeCard.kind)
        expectEqual(undoTitle(w.window), "Undo New Type")
        expect(editor.types?.types(named: "NewRefund") == [made.id] && editor.types?.hasOwnColor(made.id) == false)
        walk.press(.escape)
        walk.press(.escape)
        editor.undo()
        expect(!editor.document.shapes.contains { $0.kind == TypeCard.kind })
    },
    test("canvas draw joins fields by name, says unchanged when there's nothing new, reads and writes the same as JSON Schema, and names its types by their titles now") {
        let e = try editor(#"""
            data-type "Money" fields: "cents int\ncurrency string"
            data-type "Order" right of "Money" (gap: 120) fields: "// An order as placed\nid uuid\ntotal Money\nnote? string ≤ 80 // for the kitchen"
            """#)
        let money = try shape(e, "Money").id, ids = try require(try shape(e, "Order").typed(as: TypeCard.self)).props.fields.map(\.id)
        expectEqual(try schema(e, "Order")["properties"]?["total"]?["$ref"], .string(SchemaReferences.uri(of: money)))
        expectEqual(try schema(e, "Order")["description"], .string("An order as placed"))
        let again = #"data-type "Order" fields: "id uuid\ntotal Money\nnote? string ≤ 80""#
        expectEqual(try did(again, on: e), ["unchanged"])
        expect(try fields(e, "Order").last == "note? string ≤ 80 // for the kitchen", "a line that doesn't say what it's for leaves that")
        _ = try drawnInProcess(#"data-type "Order" fields: "total Money[]\npaid boolean = false""#, on: e)
        expectEqual(try fields(e, "Order"), ["// An order as placed", "id uuid", "total Money[]", "paid boolean = false", "note? string ≤ 80 // for the kitchen"],
                    "a new one after the one it was written after")
        expectEqual(try require(try shape(e, "Order").typed(as: TypeCard.self)).props.fields.filter { $0.name != "paid" }.map(\.id), ids)
        e.transact("Rename") { $0.update(money) { $0[TitleProperty.self] = "Price" } }
        expectEqual(try did(#"data-type "Order" fields: "total Price[]""#, on: e), ["updated"], "its words")
        expectEqual(try schema(e, "Order")["properties"]?["total"]?["items"]?["$ref"], .string(SchemaReferences.uri(of: money)), "the same type")
        expectEqual(try did(#"data-type "Order" fields: "total Price[]""#, on: e), ["unchanged"])
        // The other way: JSON Schema given, the fields read from it, each keeping its id.
        _ = try drawnInProcess(#"data-type "Order" schema: "{\"type\": \"object\", \"properties\": {\"id\": {\"type\": \"string\", \"pattern\": \"^o_\"}, \"lines\": {\"type\": \"array\", \"items\": {\"type\": \"object\", \"properties\": {\"sku\": {\"type\": \"string\"}}}}}}""#, on: e)
        expectEqual(try fields(e, "Order"), ["id? string", "lines? object[]", "lines.sku? string"])
        expectEqual(try require(try shape(e, "Order").box).height, e.shapeContext.geometry(of: try shape(e, "Order").id)?.bounds.height, "as tall as them")
        expectEqual(try require(try shape(e, "Order").typed(as: TypeCard.self)).props.fields[0].id, ids[1])
        _ = try drawnInProcess(#"data-type "Order" fields: "id string""#, on: e)
        expectEqual(try schema(e, "Order")["properties"]?["id"]?["pattern"], .string("^o_"), "what only the schema says stays")
    },
    test("it is a type of the file as a note with a schema is: a note is one by its name and is checked by its fields, and it stays a type") {
        let e = try editor(#"""
            data-type "Order" fields: "total number ≥ 0\nstatus \"open\" | \"paid\""
            sticky-note "Order 12" right of "Order" (gap: 120) is: "Order" fieldValues: {"total": -1, "status": "open"}
            """#)
        let order = try shape(e, "Order").id, note = try shape(e, "Order 12").id
        _ = e.validation?.results
        expectEqual(e.validation?.result(for: note)?.issues.map(\.message) ?? [], ["total is -1, and should be at least 0"])
        expectEqual(e.validation?.result(for: order)?.issues.map(\.message) ?? [], [])
        e.removeTypes([order])
        expect(e.document[order]?[TypeSchemaProperty.self] != nil)
        e.transact("Color") { $0.update(order) { $0[ColorProperty.self] = BuiltInColors.green.color } }
        expect(e.types?.hasOwnColor(order) == true, "a color a person gives it is its own")
        expectEqual(try fields(e, "Order"), ["total number ≥ 0", "status \"open\" | \"paid\""], "and says nothing in its fields")
        expect(try schema(e, "Order").pretty.contains("$color"))
    },
    test("a change marked on its fields is applied or discarded as any card's, its schema with it") {
        let e = try editor(#"data-type "Order" fields: "id uuid\n- amount number\n+ total Money\n+ paid boolean""#)
        expectEqual(try require(try shape(e, "Order").typed(as: TypeCard.self)).props.fields.map(\.diff), [nil, .removed, .added, .added])
        let answer = try awaitResult { () async -> Result<JSON, RPCError> in
            do throws(RPCError) { return .success(try await e.registry.hostCommands.run("changes", ["outcome": "apply"], e)) } catch { return .failure(error) }
        }
        expectEqual(try fields(e, "Order"), ["id uuid", "total Money", "paid boolean"], "\(answer)")
        expectEqual(try schema(e, "Order")["properties"]?.members?.map(\.key), ["id", "total", "paid"])
    },
    test("a declaration copied from code and pasted in a type's empty line is its fields, one step, and Undo takes them back") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        w.canvas.window?.makeFirstResponder(w.canvas)
        let walk = w.walk()
        walk.press(Chord("/"))
        w.type("type Order", with: walk)
        walk.press(.return)
        w.window.settle()
        try require(w.line, "the caret in its first line").paste(text: """
            export interface Order {
              /** Set by the shop */
              id: string;
              address?: {
                city: string;
              };
              tags: string[];
            }
            """)
        w.window.settle()
        expectEqual(try fields(editor, "Order"), ["id string // Set by the shop", "address? object", "address.city string", "tags string[]"])
        expectEqual(undoTitle(w.window), "Undo Paste Fields")
        expectEqual(try schema(editor, "Order")["required"], .array([.string("id"), .string("tags")]))
        walk.press(.escape)
        walk.press(.escape)
        editor.undo()
        expectEqual(try fields(editor, "Order"), [])
    },
    test("its fields are found, each on its row, by its name and by what its type is called now") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"""
            data-type "Money" fields: "cents int"
            data-type "Order" right of "Money" (gap: 120) fields: "id uuid\ntotal Money\nnote? string"
            """#)
        let order = try shape(editor, "Order").id, money = try shape(editor, "Money").id
        let rows = try require(try shape(editor, "Order").typed(as: TypeCard.self)).props.fields
        let find = try require(editor.find)
        find.open()
        @MainActor func hit(_ words: String) throws -> Set<String> {
            find.query = words
            spinRunLoop(until: { !find.isIndexing })
            _ = try awaitResult { await find.settled() }
            return find.fieldsHit(of: order)
        }
        expectEqual(try hit("total"), [rows[1].id.description])
        let rect = try require(find.rects(of: try require(find.results.first { $0.id == order }?.first), in: order).first)
        expect(try w.rowRect(1, of: order).insetBy(dx: -1, dy: -1).contains(rect), "marked on its row")
        editor.transact("Rename") { $0.update(money) { $0[TitleProperty.self] = "Price" } }
        expectEqual(try hit("Price"), [rows[1].id.description], "its type by its name now")
        find.close()
    },
    test("VoiceOver hears a type and how many fields it has, and what else it is called finds it in the command bar") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        try w.draw(#"data-type "Order" fields: "// What is placed\nid uuid\ntotal number""#)
        let said = try require(editor.accessibleDescription(of: try shape(editor, "Order").id))
        expectEqual([said.label, said.value], ["Order, Type", "2 fields"])
        editor.selection = editor.add(StickyNote(frame: CGRect(x: 0, y: 400, width: 200, height: 200), text: ""))
        for typed in ["interface", "struct", "schema", "dto", "enum"] {
            w.window.makeFirstResponder(w.canvas)
            w.window.type("/" + typed)
            expect(editor.slashBar?.typing?.picker?.listed.map(\.name).contains("type") == true, "\(typed): \(editor.slashBar?.typing?.picker?.listed.map(\.name) ?? [])")
            w.window.pressEscape()
            w.window.pressEscape()
        }
    },
    test("canvas draw finds a type by a title of several words, never the type its first word is") {
        let e = try editor(#"""
            data-type "Order" fields: "id uuid"
            data-type "Order Line" right of "Order" (gap: 120) fields: "sku string"
            data-type "Cart" below "Order" (gap: 120) fields: "lines Order Line[]\nlast Order Line | Order"
            """#)
        let line = SchemaValue.string(SchemaReferences.uri(of: try shape(e, "Order Line").id)), order = SchemaValue.string(SchemaReferences.uri(of: try shape(e, "Order").id))
        let said = try schema(e, "Cart")["properties"]
        expectEqual(said?["lines"]?["items"]?["$ref"], line)
        expectEqual(said?["last"]?["anyOf"]?.elements?.map { $0["$ref"] }, [line, order])
    },
])
