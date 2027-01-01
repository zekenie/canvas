import Adornments
import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import Clipboard
import CoreGraphics
import DetailPanel
import Find
import Foundation
import Frames
import LanguageModels
import Locking
import Mentions
import Publishing
import Selection
import ShippedTesting
import SlashCommands
import SwiftUI
import StickyNotes
import TestKit
import TableOfContents
import Titles
import Topology
import Types
import Validation

// Types as shipped: a note made a type with `/is-a type`, typed in its editor in the app's canvas view;
// its words and its schema kept in step by the model; a mention of another type, a `$ref` to it;
// copied with the type it refers to; and drawn by an agent with `schema:`.

/// What the model writes for a pet, its title first, as the prompt asks.
private let petAnswer = """
{
  "title": "Pet",
  "type": "object",
  "properties": {
    "name": {
      "type": "string"
    }
  }
}
"""

@MainActor let typesShippedTests = Suite("Types, as shipped", [
    test("/is-a type typed on a line of a note makes it a type in one step, Make Type, not public, editing going on; done with it, the model writes its schema and names it") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let model = ScriptedLanguageModel(), scheduler = ManualScheduler()
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: scheduler, pasteboard: pasteboard, model: model)
        let (window, _) = windowed(editor)
        let note = editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 200, height: 200), text: "a pet in my household"))
        editor.selection = note
        expect(editor.beginEditing(note))
        let view = try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the note's editor has the keyboard")
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        window.pressReturn()
        window.type("/is-a ")
        expectEqual(view.slashCommands?.choices?.listed.map(\.title), ["Type", "Relationship Type"], "no types in the file: only Type and Relationship Type")
        expectEqual(view.slashCommands?.choices?.highlightedChoice?.title, "Type")
        window.type("type")
        expectEqual(view.slashCommands?.choices?.listed.map(\.title), ["Type", "Relationship Type"], "titled so: no New type “Type”")
        window.pressReturn()
        window.settle()
        expectEqual(editor.document[note]?[TypeSchemaProperty.self]?.text, TypeSchemaProperty.starter)
        expectEqual(editor.document[note]?[PrivateProperty.self], nil, "a type is public, as every shape is")
        expectEqual(editor.undoHistory.undoName, "Make Type")
        expectEqual(editor.editingShapeID, note, "editing goes on")
        expect(editor.types?.isType(note) == true)
        expectEqual(model.requests.count, 0, "nothing asked while it's typed into")
        // Done with it: its words are ahead of the starter, so the model is asked for the schema.
        model.queue(petAnswer)
        editor.endEditing()
        scheduler.advance(by: .zero)
        spinRunLoop(until: { editor.typeSync?.status(of: note) == .idle && model.requests.count == 1 })
        expectEqual(model.lastRequest?.messages, [.user("<reads>\nValues:\n- none\nRows:\n- none\n</reads>\n\n<prompt>\na pet in my household\n</prompt>\n\n<schema>\n\(TypeSchemaProperty.starter)\n</schema>")])
        let schema = try require(editor.document[note]?[TypeSchemaProperty.self]?.text)
        expect(!schema.contains("\"title\""), "its name is the note's: \(schema)")
        expectEqual(editor.document[note]?[TitleProperty.self], "Pet", "an untitled note named by the model's title")
        expectEqual(editor.undoHistory.undoName, "Update Schema")
        // Its panel has the Schema tab.
        let layout = try require(editor.detailPanel?.layout(for: try require(editor.document[note])))
        expect(layout.tabs.map(\.title).contains("Schema"))
    },
    test("/is-a type typed on a note whose words are a JSON object: the schema is the words, the make asks the model nothing, and ending the editing asks once, for the words") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let model = ScriptedLanguageModel(), scheduler = ManualScheduler()
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: scheduler, pasteboard: pasteboard, model: model)
        let (window, _) = windowed(editor)
        let json = #"{"type": "object", "properties": {"name": {"type": "string"}}}"#
        let note = editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 200, height: 200), text: #"{"type": "object", "properties": {"name": {"type": "string"}}}"#))
        editor.selection = note
        expect(editor.beginEditing(note))
        let view = try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the note's editor has the keyboard")
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        window.pressReturn()
        window.type("/is-a ")
        window.pressReturn()
        window.settle()
        // The view has committed the line's removal before the command read the words: else they would not parse.
        expectEqual(editor.document[note]?[TypeSchemaProperty.self]?.text, json, "the words are the schema")
        expectEqual(editor.undoHistory.undoName, "Make Type")
        expect(editor.types?.isType(note) == true)
        expectEqual(model.requests.count, 0, "the make asks nothing")
        model.queue("a thing with a name")
        editor.endEditing()
        scheduler.advance(by: .zero)
        spinRunLoop(until: { editor.typeSync?.status(of: note) == .idle && model.requests.count == 1 })
        expectEqual(model.requests.count, 1, "one request, for the words")
    },
    test("a type made private by hand is private, and a type still: /private on it, Remove Type leaves it private and undo brings the type back, /public makes it public again") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let note = editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 200, height: 200), text: "a pet in my household"))
        editor.makeType(note)
        expectEqual(editor.document[note]?[PrivateProperty.self], nil, "a type is public, as every shape is")
        let state = try require(editor.slashCommands)
        expect(state.commands(for: note).map(\.name).contains("private"), "/private is offered on a type")
        expect(state.run("private", on: note, with: SlashArguments("")))
        expectEqual(editor.document[note]?[PrivateProperty.self], true)
        expect(editor.types?.isType(note) == true)
        editor.removeType(note)
        expectEqual(editor.document[note]?[PrivateProperty.self], true, "Remove Type leaves whether it is private")
        editor.undo()
        expect(editor.types?.isType(note) == true)
        expect(state.run("public", on: note, with: SlashArguments("")))
        expectEqual(editor.document[note]?[PrivateProperty.self], nil)
        expect(editor.types?.isType(note) == true)
    },
    test("Is a ▸ sits in a shape's menu right after Lock, with no line between; an arrow's has it with the relationship types and no Type, a frame's has the plain types and no Type; a locked note reads Unlock, Is a") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let (window, canvas) = windowed(editor)
        _ = editor.addTypeNote(TypeSchemaProperty.starter, title: "Person", frame: CGRect(x: 500, y: 100, width: 200, height: 200))
        let employment = editor.addTypeNote(TypeSchemaProperty.starter, title: "Employment", frame: CGRect(x: 800, y: 100, width: 200, height: 200))
        editor.transact { $0.update(employment) { $0[RelationshipProperty.self] = true } }
        let note = editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 200, height: 200), text: "Ann"))
        let arrow = editor.add(Arrow(start: .free(CGPoint(x: 40, y: 500)), end: .free(CGPoint(x: 340, y: 500))))
        let frame = editor.add(Frame(frame: CGRect(x: 40, y: 560, width: 300, height: 200)), title: "Group")
        @MainActor func outline(at point: CGPoint, _ time: TimeInterval) -> [String] {
            canvas.menu(for: window.mouse(.rightMouseDown, at: point, time: time))?.outline ?? ["no menu"]
        }
        let noteMenu = outline(at: CGPoint(x: 200, y: 200), 1)
        let lock = try require(noteMenu.firstIndex(of: "Lock"))
        expectEqual(Array(noteMenu[lock...].prefix(7)), ["Lock", "Is a ▸", "  Type", "  Relationship Type", "  —", "  Person", "Color ▸"], "a note: plain types, \(noteMenu)")
        let arrowMenu = outline(at: CGPoint(x: 190, y: 500), 2)
        expect(arrowMenu.contains("Is a ▸") && arrowMenu.contains("  Employment") && !arrowMenu.contains("  Person") && !arrowMenu.contains("  Type")
               && !arrowMenu.contains("  Relationship Type"), "an arrow: relationship types, \(arrowMenu)")
        let frameMenu = outline(at: CGPoint(x: 200, y: 700), 3)
        expect(frameMenu.contains("Is a ▸") && frameMenu.contains("  Person") && !frameMenu.contains("  Type")
               && !frameMenu.contains("  Relationship Type"), "a frame: plain types, and it can't be one, \(frameMenu)")
        _ = (arrow, frame)
        editor.lock([note])
        let locked = outline(at: CGPoint(x: 200, y: 200), 4)
        let unlock = try require(locked.firstIndex(of: "Unlock"))
        expectEqual(locked[unlock + 1], "Is a ▸", "\(locked)")
    },
    test("an arrow that is a Friendship takes values as a note does, and its panel has the Fields: a one-line box and a checkbox, a note's the same") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let friendship = editor.addTypeNote(#"{"type": "object", "properties": {"since": {"type": "number"}, "close": {"type": "boolean"}}}"#, title: "Friendship",
                                            frame: CGRect(x: 500, y: 100, width: 200, height: 200))
        let arrow = editor.add(Arrow(start: .free(CGPoint(x: 40, y: 500)), end: .free(CGPoint(x: 340, y: 500))))
        let note = editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 200, height: 200), text: "Ann and Bo"))
        editor.addTypeLink(friendship, to: arrow)
        editor.addTypeLink(friendship, to: note)
        let writer = try require(editor.fieldWriter)
        expect(writer.setTyped("2019", as: .number(integer: false), at: FieldPath(field: "since"), of: arrow))
        expectEqual(editor.document[arrow]?[FieldValuesProperty.self]?["since"], 2019)
        expectEqual(editor.undoHistory.undoName, "Change Since")
        editor.undo()
        expectEqual(editor.document[arrow]?[FieldValuesProperty.self], nil)
        for shape in [arrow, note] {
            let layout = try require(editor.detailPanel?.layout(for: try require(editor.document[shape])))
            expectEqual(layout.sections(in: .of(TypesTab.self)).map(\.section), ["types", "fields", "autofill"])
        }
        let host = NSHostingView(rootView: try require(editor.registry.hostInspector).view(for: editor, onExit: {}))
        host.frame = CGRect(x: 0, y: 0, width: DetailStyle.idealWidth, height: 700)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = host
        window.appearance = NSAppearance(named: .aqua)
        editor.selection = arrow
        window.spin { host.descendants(NSTextView.self).contains { !$0.isFieldEditor } }
        let boxes = host.descendants(NSTextView.self).filter { !$0.isFieldEditor && $0.accessibilityLabel() != FieldWords.addValue }
        expectEqual(boxes.count, 1, "since")
        expectEqual(host.descendants(NSTextView.self).filter { $0.accessibilityLabel() == FieldWords.addValue }.count, 1, "and the line that adds a value")
        window.spin { !host.controls(.checkBox).isEmpty }
        expectEqual(host.controls(.checkBox).map(\.state), [.off], "close")
    },
    test("@ typed on /is-a's line is a letter: no picker, and the choice list stays") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let (window, _) = windowed(editor)
        let note = editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 200, height: 200), text: "Ann"))
        editor.selection = note
        expect(editor.beginEditing(note))
        let view = try require(window.firstResponder as? MentionTextView<AnyMentionable>)
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        window.pressReturn()
        window.type("/is-a ")
        window.type("@")
        expect(view.picker == nil, "no mention picker")
        expect(view.string.hasSuffix("/is-a @"))
        expect(view.slashCommands?.choices != nil, "the choice list stays")
    },
    test("a mention of another type in a type's words is a $ref to it in the schema the model writes; a mention of a note that isn't a type stays words") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let model = ScriptedLanguageModel(), scheduler = ManualScheduler()
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: scheduler, pasteboard: pasteboard, model: model)
        let address = editor.addTypeNote(#"{"type": "object", "properties": {"street": {"type": "string"}}}"#, text: "An address: its street",
                                         title: "Address", frame: CGRect(x: 400, y: 100, width: 200, height: 200))
        let zeke = editor.add(StickyNote(frame: CGRect(x: 700, y: 100, width: 200, height: 200), text: "Owner"), title: "Zeke")
        let house = editor.addTypeNote(TypeSchemaProperty.starter, title: "House")
        editor.transact("Typing") { $0.update(house, as: StickyNote.self) {
            $0.props.text = MentionText([.text("A house: its "), .mention(address, label: "Address"), .text(", as "), .mention(zeke, label: "Zeke"), .text(" says")])
        } }
        model.queue(#"{"type": "object", "properties": {"address": {"$ref": "@Address"}}}"#)
        try require(editor.typeSync).commit(house)
        spinRunLoop(until: { model.requests.count == 1 && editor.typeSync?.status(of: house) == .idle })
        let message = try require(model.lastRequest?.messages.first?.text)
        expect(message.hasPrefix("<schemas>\n@Address\n</schemas>"), message)
        expect(message.contains("A house: its @Address, as Zeke says"), message)
        expect(message.contains(#""title": "House""#), "the type's name, for the model: \(message)")
        expectEqual(editor.schemaText(house), #"{"type": "object", "properties": {"address": {"$ref": "\#(SchemaReferences.uri(of: address))"}}}"#)
        expectEqual(editor.mentions?.mentioners(of: address), [house])
    },
    test("a type copied with the type it refers to refers to the copy, in its schema and its words; copied alone, to the original") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let address = editor.addTypeNote(#"{"type": "object", "properties": {"city": {"type": "string"}}}"#, title: "Address",
                                         frame: CGRect(x: 400, y: 0, width: 200, height: 200))
        let uri = SchemaReferences.uri(of: address)
        let house = editor.addTypeNote("{\"type\": \"object\", \"properties\": {\"address\": {\"$ref\": \"\(uri)\"}}}",
                                       text: MentionText([.text("A house at its "), .mention(address, label: "Address")]), title: "House")
        editor.selectedShapeIDs = [address, house]
        editor.perform(.copy)
        let before = editor.document
        editor.perform(.paste)
        let byOriginal = Dictionary(uniqueKeysWithValues: editor.shapes(since: before).map { ($0.copiedFrom!, $0.id) })
        let copyOfAddress = try require(byOriginal[address])
        let copied = try require(editor.document[try require(byOriginal[house])])
        expectEqual(SchemaReferences.refs(in: try require(copied[TypeSchemaProperty.self]?.text)).map(\.shape), [copyOfAddress])
        expectEqual(copied.typed(as: StickyNote.self)?.props.text.mentioned, [copyOfAddress])
        expect(editor.types?.isType(copied.id) == true, "a copy of a type is a type")
        editor.selectedShapeIDs = [house]
        editor.perform(.copy)
        let again = editor.document
        editor.perform(.paste)
        let alone = try require(editor.shapes(since: again).first)
        expectEqual(SchemaReferences.refs(in: try require(alone[TypeSchemaProperty.self]?.text)).map(\.shape), [address])
        expectEqual(alone.typed(as: StickyNote.self)?.props.text.mentioned, [address])
    },
    test("canvas draw makes a type with schema:, named by its title; a $ref to a shape not in the file is warned of; the model isn't asked") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        try configureBoards(pasteboard: pasteboard)
        let board = newBoard()
        defer { board.close() }
        let server = try startCommandServer(boards: [board], frontmost: board)
        defer { server.stop() }
        let order = scripted(#"{"type": "object", "properties": {"id": {"type": "string"}}}"#)
        let result = try canvas(server, ["draw", #"sticky-note "Order" text: "An order: its id" schema: "\#(order)""#])
        expectEqual(result.status, 0, result.error)
        let type = try require(board.editor.document.shapes.first)
        expectEqual(type[TypeSchemaProperty.self]?.text, #"{"type": "object", "properties": {"id": {"type": "string"}}}"#)
        expectEqual(board.editor.registry.title(of: type), "Order")
        expect(board.editor.types?.isType(type.id) == true)
        expectEqual(board.editor.typeSync?.status(of: type.id), .idle, "what an agent wrote is in step")
        // Found by a query, as a note with a schema.
        let found = try JSON(text: canvas(server, ["query", "--brief", "sticky-note[schema]"]).output)
        expectEqual(found["count"], 1)
        // A $ref to a shape that isn't in the file: drawn, and warned of.
        let gone = ShapeID()
        let dangling = scripted(#"{"type": "object", "properties": {"a": {"$ref": "\#(SchemaReferences.uri(of: gone))"}}}"#)
        let warned = try canvas(server, ["draw", #"sticky-note "Line" schema: "\#(dangling)""#])
        expectEqual(warned.status, 0, warned.error)
        let warnings = try JSON(text: warned.output)["warnings"]?.arrayValue ?? []
        expect(warnings.contains { $0["attribute"] == "schema" && $0["message"]?.stringValue?.contains(gone.description) == true }, warned.output)
    },

    test("/is-a typed on a line of a note and a type picked make it an instance in one step, Add Type, editing going on and the line gone; its chip sits above it, and the arrow's label does the same") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let (window, _) = windowed(editor)
        let person = editor.addTypeNote(TypeSchemaProperty.starter, title: "Person", frame: CGRect(x: 500, y: 100, width: 200, height: 200))
        let employment = editor.addTypeNote(TypeSchemaProperty.starter, title: "Employment", frame: CGRect(x: 800, y: 100, width: 200, height: 200))
        editor.transact { $0.update(employment) { $0[RelationshipProperty.self] = true } }
        let zeke = editor.add(StickyNote(frame: CGRect(x: 500, y: 400, width: 200, height: 200), text: "Owner"), title: "Zeke")
        let ann = editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 200, height: 200), text: "Ann"))
        @MainActor func view() throws -> MentionTextView<AnyMentionable> {
            try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the editor has the keyboard")
        }
        editor.selection = ann
        expect(editor.beginEditing(ann))
        let editing = try view()
        editing.setSelectedRange(NSRange(location: editing.textStorage?.length ?? 0, length: 0))
        window.pressReturn()
        window.type("/is-a ")
        let rows = try require(editing.slashCommands?.choices, "the choices")
        expectEqual(rows.listed.map(\.title), ["Type", "Relationship Type", "Person"], "no Zeke (not a type), not Ann herself, and no Employment: a relationship type is an arrow's")
        expectEqual(rows.highlightedChoice?.title, "Person", "the first type")
        window.type("per")
        expectEqual(rows.listed.map(\.title), ["Person", "New type “Per”"], "the match, then the new type, last")
        expectEqual(rows.highlightedChoice?.title, "Person", "the match is the highlighted row: Return picks it")
        window.pressReturn()
        expectEqual(editor.document[ann]?[IsAProperty.self]?.map(\.shape), [person])
        expectEqual(editor.editingShapeID, ann, "editing goes on")
        expectEqual(editor.document[ann]?.typed(as: StickyNote.self)?.props.text.plainText(), "Ann\n", "the line is gone from its text, the line break is not")
        expectEqual(editor.undoHistory.undoName, "Add Type")
        expectEqual(editor.types?.instances(of: person), [ann])
        window.pressEscape()
        let chips = editor.adornmentFrames(of: ann).filter { $0.adornment == .of(TypeChips.self) }
        expectEqual(chips.map { $0.label.text ?? "" }, ["Person"])
        expect(chips[0].rect.maxY <= 100, "above the note")
        editor.undo()
        expectEqual(editor.document[ann]?[IsAProperty.self], nil)
        expect(zeke != person)

        // The arrow's label: the same command, the same step, the relationship type's pill leading the label.
        let arrow = editor.add(Arrow(start: .free(CGPoint(x: 100, y: 700)), end: .free(CGPoint(x: 500, y: 700)), text: "keep"))
        editor.selection = arrow
        expect(editor.beginEditing(arrow))
        let label = try view()
        label.setSelectedRange(NSRange(location: 4, length: 0))
        window.pressReturn()
        window.type("/is-a ")
        expectEqual(try require(label.slashCommands?.choices).listed.map(\.title), ["Employment"], "no Type row on a label, and no plain type")
        window.pressReturn()
        window.settle()
        expectEqual(editor.document[arrow]?[IsAProperty.self]?.map(\.shape), [employment])
        expectEqual(editor.document[arrow]?.typed(as: Arrow.self)?.props.text.plainText(), "keep\n")
        expectEqual(editor.undoHistory.undoName, "Add Type")
        window.pressEscape()
        let labelFrame = try require(editor.arrowLabelFrame(of: arrow))
        let pills = editor.adornmentFrames(of: arrow).filter { $0.adornment == .of(RelationshipPill.self) }
        expectEqual(pills.map { $0.label.text ?? "" }, ["Employment"])
        expect(labelFrame.contains(pills[0].rect), "in the label's cut, ahead of its words: \(pills[0].rect) in \(labelFrame)")
        expect(editor.adornmentFrames(of: arrow).filter { $0.adornment == .of(TypeChips.self) }.isEmpty, "no chip above it")
    },
    test("/is-a company typed on a note offers New type “Company”; Return puts a white type note beside it, in editing, and links the note: one step, New Type; undo takes both, then the typing") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let model = ScriptedLanguageModel(), scheduler = ManualScheduler()
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: scheduler, pasteboard: pasteboard, model: model)
        let (window, _) = windowed(editor)
        let ann = editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 200, height: 200), text: "Ann"))
        editor.selection = ann
        expect(editor.beginEditing(ann))
        let editing = try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the editor has the keyboard")
        editing.setSelectedRange(NSRange(location: editing.textStorage?.length ?? 0, length: 0))
        window.pressReturn()
        window.type("/is-a company")
        let rows = try require(editing.slashCommands?.choices, "the choices")
        expectEqual(rows.listed.map(\.title), ["New type “Company”"], "nothing matches: the one row")
        expectEqual(rows.highlightedChoice?.title, "New type “Company”")
        window.pressReturn()
        window.settle()
        let made = try require(editor.document.shapes.map(\.id).first { $0 != ann }, "the new note")
        expectEqual(editor.document[made]?[TitleProperty.self], "Company")
        expectEqual(editor.document[made]?[TypeSchemaProperty.self]?.text, TypeSchemaProperty.starter)
        expectEqual(editor.document[made]?[PrivateProperty.self], nil, "public, as every shape is")
        expectEqual(editor.document[made]?.typed(as: StickyNote.self)?.props.text.plainText(), "", "no words yet")
        expectEqual(editor.document[ann]?[IsAProperty.self]?.map(\.shape), [made])
        expectEqual(editor.document[ann]?.typed(as: StickyNote.self)?.props.text.plainText(), "Ann\n", "the line is gone from its text")
        expectEqual(editor.selectedShapeIDs, [made])
        expectEqual(editor.editingShapeID, made, "the new note is edited, and the owner's editing has ended")
        let beside = try require(editor.document[made]?.box), annBox = try require(editor.document[ann]?.box)
        expect(beside.minX >= annBox.maxX && !beside.intersects(annBox), "right of it: \(beside) beside \(annBox)")
        expectEqual(model.requests.count, 0, "an empty type asks nothing")
        // The owner's chip is the type's.
        let chips = editor.adornmentFrames(of: ann).filter { $0.adornment == .of(TypeChips.self) }
        expectEqual(chips.map { $0.label.text ?? "" }, ["Company"])
        // Words typed into the new note before its editing ends are in the one step.
        window.type("a firm")
        editor.endEditing()
        expectEqual(editor.undoHistory.undoName, "New Type")
        editor.undo()
        expectEqual(editor.document[made], nil, "the note goes")
        expectEqual(editor.document[ann]?[IsAProperty.self], nil, "and the link")
        expectEqual(editor.undoHistory.undoName, "Typing", "then the owner's own editing")
    },
    test("/is-a co typed on a note with a Company type in the file lists Company and then New type “Co”; Return picks Company, and the last row puts a type called Co beside the note: one step, New Type") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let (window, _) = windowed(editor)
        let company = editor.addTypeNote(TypeSchemaProperty.starter, title: "Company", frame: CGRect(x: 500, y: 100, width: 200, height: 200))
        let ann = editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 200, height: 200), text: "Ann"))
        let bo = editor.add(StickyNote(frame: CGRect(x: 100, y: 400, width: 200, height: 200), text: "Bo"))
        @MainActor func list(_ note: ShapeID) throws -> SlashChoicePicker {
            editor.selection = note
            expect(editor.beginEditing(note))
            let editing = try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the editor has the keyboard")
            editing.setSelectedRange(NSRange(location: editing.textStorage?.length ?? 0, length: 0))
            window.pressReturn()
            window.type("/is-a co")
            return try require(editing.slashCommands?.choices, "the choices")
        }
        let first = try list(ann)
        expectEqual(first.listed.map(\.title), ["Company", "New type “Co”"])
        expectEqual(first.highlightedChoice?.title, "Company", "the best match, so Return picks it")
        window.pressReturn()
        window.settle()
        expectEqual(editor.document[ann]?[IsAProperty.self]?.map(\.shape), [company])
        expectEqual(editor.document.shapes.count, 3, "no new note")
        expectEqual(editor.undoHistory.undoName, "Add Type")
        window.pressEscape()

        let second = try list(bo)
        expectEqual(second.listed.map(\.title), ["Company", "New type “Co”"])
        window.press("\u{F701}", code: 125)
        expectEqual(second.highlightedChoice?.title, "New type “Co”")
        window.pressReturn()
        window.settle()
        let made = try require(editor.document[bo]?[IsAProperty.self]?.first?.shape)
        expect(made != company)
        expectEqual(editor.document[made]?[TitleProperty.self], "Co")
        expectEqual(editor.document[made]?[TypeSchemaProperty.self]?.text, TypeSchemaProperty.starter)
        expectEqual(editor.document[company]?[TitleProperty.self], "Company", "Company is as it was")
        expectEqual(editor.document[bo]?.typed(as: StickyNote.self)?.props.text.plainText(), "Bo\n", "the line is gone from its text")
        expectEqual(editor.editingShapeID, made, "the new note is edited")
        expectEqual(editor.undoHistory.undoName, "New Type")
        window.pressEscape()
    },
    test("/is-a on ten notes selected: New type “Feat” puts one type note beside them and makes all ten Feats and the frame one too, in one step, New Type; a frame selected with them is one of the shapes it acts on, and so it is a Feat too; undo takes the note and the ten links") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        var notes: [ShapeID] = []
        for index in 0..<10 {
            let origin = CGPoint(x: 100 + CGFloat(index % 5) * 240, y: 100 + CGFloat(index / 5) * 240)
            notes.append(editor.add(StickyNote(frame: CGRect(origin: origin, size: CGSize(width: 200, height: 200)), text: MentionText(plain: "Note \(index)"))))
        }
        let frame = editor.add(Frame(frame: CGRect(x: 100, y: 800, width: 400, height: 300)), title: "Group")
        editor.selectedShapeIDs = notes + [frame]
        let state = try require(editor.slashCommands)
        let command = try require(state.command(named: "is-a", for: .selection(notes + [frame])), "/is-a is offered for the selection")
        expectEqual(command.shapes, notes + [frame], "a frame can be of a type")
        expectEqual(command.targetCount, 11)
        expect(!command.isPartial)
        expectEqual(command.choices().map(\.title), [], "no types in the file yet, and a frame can't be one: Type is offered when every shape can be")
        let row = try require(command.choice(otherwise: "feat"), "the New type row")
        expectEqual(row.title, "New type “Feat”")
        expect(state.run(command, choosing: row))
        let feat = try require(editor.document.shapes.map(\.id).first { !notes.contains($0) && $0 != frame }, "the new note")
        expectEqual(editor.document.shapes.count, 12, "one note")
        expectEqual(editor.document[feat]?[TitleProperty.self], "Feat")
        expectEqual(editor.document[feat]?[TypeSchemaProperty.self]?.text, TypeSchemaProperty.starter)
        expectEqual(editor.document[feat]?[PrivateProperty.self], nil, "public, as every shape is")
        for note in notes { expectEqual(editor.document[note]?[IsAProperty.self]?.map(\.shape), [feat], "Note \(notes.firstIndex(of: note) ?? -1) is a Feat") }
        expectEqual(editor.document[frame]?[IsAProperty.self]?.map(\.shape), [feat], "the frame is a Feat")
        expectEqual(editor.types?.instances(of: feat), Set(notes + [frame]))
        expectEqual(editor.undoHistory.undoName, "New Type")
        expectEqual(editor.selectedShapeIDs, [feat])
        // Beside the box around the ten, clear of each.
        let around = (notes + [frame]).compactMap { editor.document[$0]?.box }.reduce(CGRect.null) { $0.union($1) }
        let box = try require(editor.document[feat]?.box)
        expect(!box.intersects(around), "beside the ten: \(box) and \(around)")
        editor.endEditing()
        editor.undo()
        expectEqual(editor.document[feat], nil, "the note goes")
        for note in notes + [frame] { expectEqual(editor.document[note]?[IsAProperty.self], nil, "and the links, in the one step") }
    },
    test("New type from an arrow's label puts a note beside the arrow; in a frame the new note is in the frame") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let (window, _) = windowed(editor)
        @MainActor func view() throws -> MentionTextView<AnyMentionable> {
            try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the editor has the keyboard")
        }
        let arrow = editor.add(Arrow(start: .free(CGPoint(x: 100, y: 700)), end: .free(CGPoint(x: 500, y: 700)), text: "keep"))
        editor.selection = arrow
        expect(editor.beginEditing(arrow))
        let label = try view()
        label.setSelectedRange(NSRange(location: 4, length: 0))
        window.pressReturn()
        window.type("/is-a vendor")
        expectEqual(try require(label.slashCommands?.choices).listed.map(\.title), ["New type “Vendor”"])
        window.pressReturn()
        window.settle()
        let made = try require(editor.document.shapes.map(\.id).first { $0 != arrow })
        expectEqual(editor.document[made]?.kind, StickyNote.kind, "a note")
        expectEqual(editor.document[arrow]?[IsAProperty.self]?.map(\.shape), [made])
        expectEqual(editor.document[made]?[RelationshipProperty.self], true, "an arrow's new type is a relationship type, with no ends")
        expect(editor.editingShapeID != arrow, "the label's editing has ended")
        expectEqual(editor.undoHistory.undoName, "New Relationship Type")

        // In a frame, where it falls inside.
        let hold = editor.add(Frame(frame: CGRect(x: 1000, y: 100, width: 900, height: 500)), title: "Group")
        let inner = editor.add(StickyNote(frame: CGRect(x: 1040, y: 160, width: 200, height: 200), text: "Eve"))
        editor.put([inner], in: hold)
        editor.selection = inner
        expect(editor.beginEditing(inner))
        let editing = try view()
        editing.setSelectedRange(NSRange(location: editing.textStorage?.length ?? 0, length: 0))
        window.pressReturn()
        window.type("/is-a guest")
        window.pressReturn()
        window.settle()
        let guest = try require(editor.document[inner]?[IsAProperty.self]?.first?.shape)
        expectEqual(editor.file.record(guest)?.container, hold, "in the frame")
    },
    test("New type beside a note in a locked frame puts nothing down: no note, no link, no step") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let ann = editor.add(StickyNote(frame: CGRect(x: 140, y: 140, width: 200, height: 200), text: "Ann"))
        let hold = editor.add(Frame(frame: CGRect(x: 100, y: 100, width: 900, height: 500)), title: "Locked")
        editor.put([ann], in: hold)
        editor.lock([hold])
        let before = editor.document.shapes.count
        let steps = editor.undoHistory.undoName
        expectEqual(editor.newType(named: "Company", besides: ann), nil)
        expectEqual(editor.document.shapes.count, before, "nothing placed")
        expectEqual(editor.document[ann]?[IsAProperty.self], nil, "no link")
        expectEqual(editor.undoHistory.undoName, steps, "no step")
    },
    test("a copy of an instance copied with its type is an instance of the copy, copied alone of the original; the is-a edge and the index follow, and a query finds the instances by their edge") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let person = editor.addTypeNote(TypeSchemaProperty.starter, title: "Person", frame: CGRect(x: 400, y: 0, width: 200, height: 200))
        let ann = editor.add(StickyNote(frame: CGRect(x: 0, y: 0, width: 200, height: 200), text: "Ann"))
        editor.addTypeLink(person, to: ann)
        expectEqual(editor.types?.instances(of: person), [ann])
        editor.selectedShapeIDs = [person, ann]
        editor.perform(.copy)
        let before = editor.document
        editor.perform(.paste)
        let byOriginal = Dictionary(uniqueKeysWithValues: editor.shapes(since: before).map { ($0.copiedFrom!, $0.id) })
        let copyOfPerson = try require(byOriginal[person]), copyOfAnn = try require(byOriginal[ann])
        expectEqual(editor.document[copyOfAnn]?[IsAProperty.self]?.map(\.shape), [copyOfPerson])
        editor.selectedShapeIDs = [ann]
        editor.perform(.copy)
        let again = editor.document
        editor.perform(.paste)
        let alone = try require(editor.shapes(since: again).first)
        expectEqual(alone[IsAProperty.self]?.map(\.shape), [person])
        expectEqual(editor.types?.instances(of: person), [ann, alone.id])
        expectEqual(editor.types?.instances(of: copyOfPerson), [copyOfAnn])
    },
    test("a duplicate and a pasted copy of a wrong note hold its values and say the same: the same issues, the same check") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let person = editor.addTypeNote(FieldFixtures.person.schema, title: "Person", frame: CGRect(x: 400, y: 0, width: 200, height: 200), id: FieldFixtures.personID)
        let ann = editor.add(StickyNote(frame: CGRect(x: 0, y: 0, width: 200, height: 200), text: "Ann"))
        editor.addTypeLink(person, to: ann)
        editor.transact("Values") { $0.update(ann) { $0[FieldValuesProperty.self] = FieldValues(["email": "ann@"]) } }
        let checks = try require(editor.fieldChecks)
        @MainActor func said(_ id: ShapeID) throws -> (messages: [String], problems: [String]) {
            (editor.validation?.result(for: id)?.issues.map(\.message) ?? [], try require(editor.document[id]).map { checks.fullCheck(of: $0).problems.map(\.message) } ?? [])
        }
        let original = try said(ann)
        expectEqual(original.messages, ["name is needed", #"email should be an email address, not "ann@""#], "what Person needs, and the email")
        expectEqual(original.problems.count, 2, "the email, and the name Person needs")
        let duplicates = editor.duplicate([ann])
        let duplicate = try require(duplicates.first)
        expectEqual(editor.document[duplicate]?[FieldValuesProperty.self], editor.document[ann]?[FieldValuesProperty.self])
        let duplicated = try said(duplicate)
        expectEqual(duplicated.messages, original.messages)
        expectEqual(duplicated.problems, original.problems)
        editor.selectedShapeIDs = [ann]
        editor.perform(.copy)
        let before = editor.document
        editor.perform(.paste)
        let pasted = try require(editor.shapes(since: before).first).id
        let copied = try said(pasted)
        expectEqual(copied.messages, original.messages)
        expectEqual(copied.problems, original.problems)
    },
    test("a note made a type keeps its width, with its rows under its words once the read lands; a note that is one has the room for them, as wide as it was") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let model = ScriptedLanguageModel(), scheduler = ManualScheduler()
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: scheduler, pasteboard: pasteboard, model: model)
        let note = editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 200, height: 200), text: "a pet in my household"))
        let ann = editor.add(StickyNote(frame: CGRect(x: 500, y: 100, width: 200, height: 200), text: "Ann"))
        model.holdsAnswers = true
        model.queue(petAnswer)
        editor.makeType(note)
        expectEqual(editor.shapeContext.frame(of: note)?.width, 200, "white, with nothing under its words until the read starts")
        scheduler.advance(by: .zero)
        expectEqual(editor.typeSync?.status(of: note), .updating(.schema), "the read starts on the next turn, with no wait")
        expectEqual(editor.rowBook?.spot(of: note), .reading, "the bars")
        expectEqual(editor.shapeContext.frame(of: note)?.width, 200, "at the note's own width")
        spinRunLoop(until: { model.waiting == 1 })
        model.release()
        spinRunLoop(until: { editor.typeSync?.status(of: note) == .idle })
        expectEqual(editor.rowBook?.rows(of: note).map(\.name), ["name"])
        let paper = try require(editor.shapeContext.frame(of: note))
        expectEqual(paper.width, 200)
        _ = renderBitmap(editor, size: CGSize(width: 900, height: 500))
        editor.addTypeLink(note, to: ann)
        let room = try require(editor.shapeContext.frame(of: ann))
        expectEqual(room.width, 200, "rows never widen a note")
        expectEqual(editor.rowBook?.rows(of: ann).map(\.name), ["name"])
        expectEqual(editor.document[ann]?.box?.width, 200, "what is stored is as it was")
    },
    test("the first minute of a note that is one: a click on `add name` of a note that is not selected, three letters, Tab, three more, Return: two values, two steps, editing ended") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let h = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, pasteboard: pasteboard, model: ScriptedLanguageModel()) }
        let editor = h.editor
        let (window, _) = windowed(editor)
        editor.viewportDidResize(to: CGSize(width: 800, height: 600))
        let person = FieldFixtures.person
        editor.addTypeNote(person.schema, text: MentionText(plain: person.words), title: person.title, frame: CGRect(x: 900, y: 40, width: 200, height: 200), id: person.id)
        var ann = ShapeRecord(StickyNote(frame: CGRect(x: 60, y: 60, width: 200, height: 200), text: "Ann Lee, staff engineer."))
        ann[IsAProperty.self] = [TypeLink(person.id)]
        let id = ann.id
        editor.transact("Add Note") { $0.insert(AnyShapeRecord(ann)) }
        let other = editor.add(StickyNote(frame: CGRect(x: 400, y: 60, width: 200, height: 100), text: "Another"))
        editor.selection = other
        let rows = try require(editor.rowBook).rows(of: id)
        let name = try require(rows.first { $0.name == "name" })
        expectEqual(name.content, .empty("add name"))
        h.click(at: h.view(CGPoint(x: name.valueRect.minX + 6, y: name.rect.midY)))
        expectEqual(editor.selection, id, "selected alone")
        expectEqual(editor.editingShapeID, id, "and edited at once")
        window.type("Ann")
        @MainActor func value(_ key: String) -> JSONValue? { editor.document[id]?[FieldValuesProperty.self]?.value(at: FieldPath(field: key)) }
        expectEqual(value("name"), "Ann")
        editor.undoHistory.seal()
        window.press("\t", code: 48)
        window.type("ann")
        expectEqual(value("email"), "ann")
        window.pressReturn()
        expectEqual(editor.editingShapeID, nil, "Return is done")
        expectEqual(value("name"), "Ann")
        expectEqual(editor.undoHistory.undoName, "Change Email")
        editor.undo()
        expectEqual(editor.undoHistory.undoName, "Change Name")
        expectEqual(value("email"), nil)
        editor.undo()
        expectEqual(value("name"), nil, "two steps, and the note is as it began")
        expect(editor.document[id] != nil)
    },
    test("a draw of a type and an instance in one script reports the instance's laid-out frame, and the notes are laid out so") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        let schema = #"{"type": "object", "properties": {"name": {"type": "string"}, "email": {"type": "string"}, "city": {"type": "string"}}}"#
        let drew = try drawnInProcess("""
            sticky-note "Person" text: "A person: a name, an email and a city" schema: "\(scripted(schema))"
            sticky-note "Ann" text: "Ann" is: "Person" right of "Person"
            """, on: editor)
        let rows = try require(drew["changes"]?.arrayValue)
        expectEqual(rows.count, 2)
        let size = rows.map { $0["at"]?.arrayValue?.last?.arrayValue?.compactMap(\.numberValue) }
        let ann = try require(editor.document.shapes.first { $0[TitleProperty.self] == "Ann" })
        let laidOut = try require(editor.shapeContext.frame(of: ann.id))
        expectEqual(size[1], [laidOut.width, laidOut.height].map(Double.init), "the size draw reports is the one the note is laid out at")
        expectEqual(laidOut.width, StickyNote.defaultSize.width, "a new note's width, which rows never widen")
        expect(laidOut.height > 200 - 1, "room for its words and its rows: \(laidOut)")
    },
    test("a name typed in a Person's row titles the note: the chip and no pill, the table of contents and a mention read the name, and Find counts it once") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let h = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, pasteboard: pasteboard, model: ScriptedLanguageModel()) }
        let editor = h.editor
        let (window, _) = windowed(editor)
        editor.viewportDidResize(to: CGSize(width: 800, height: 600))
        let person = FieldFixtures.namedPerson
        editor.addTypeNote(person.schema, text: MentionText(plain: person.words), title: person.title, frame: CGRect(x: 900, y: 40, width: 200, height: 200), id: person.id)
        var ann = ShapeRecord(StickyNote(frame: CGRect(x: 60, y: 60, width: 200, height: 200), text: "Staff engineer."))
        ann[IsAProperty.self] = [TypeLink(person.id)]
        let id = ann.id
        editor.transact("Add Note") { $0.insert(AnyShapeRecord(ann)) }
        editor.selection = editor.add(StickyNote(frame: CGRect(x: 400, y: 60, width: 200, height: 100), text: "Another"))
        let name = try require(try require(editor.rowBook).rows(of: id).first { $0.name == "name" })
        h.click(at: h.view(CGPoint(x: name.valueRect.minX + 6, y: name.rect.midY)))
        expectEqual(editor.editingShapeID, id)
        window.type("Ann Lee")
        window.pressReturn()
        expectEqual(editor.editingShapeID, nil)
        expectEqual(editor.document[id]?[TitleProperty.self], "Ann Lee", "the title follows the name")
        let adornments = editor.adornmentFrames(of: id)
        expectEqual(adornments.filter { $0.adornment == .of(TypeChips.self) }.map { $0.label.text ?? "" }, ["Person"])
        expect(!adornments.contains { $0.adornment == .of(TitlePill.self) }, "the chip alone, no pill")
        let listed = try require(editor.tableOfContents).entries.first { $0.id == id }
        expectEqual(listed?.label?.title, "Ann Lee", "the table of contents reads the name")
        expectEqual(editor.mentions?.resolve(id).appearance?.label, "Ann Lee", "and a mention of it")
        let find = try require(editor.find)
        find.open()
        find.query = "Ann Lee"
        while find.isIndexing { h.wait(0) }
        _ = try awaitResult { await find.settled() }
        expectEqual(find.total, 1, "the name is found once, in its row")
        expectEqual(find.texts(of: id), ["Staff engineer.", "Ann Lee"], "its words and the row's text; the title's is left out")
        editor.undo()
        expectEqual(editor.document[id]?[TitleProperty.self], nil, "one step, the title with the value")
    },
    test("/is-a Person typed on a note that already holds a name titles it once, in the same Add Type step; a titled note keeps its title") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let (window, _) = windowed(editor)
        let person = FieldFixtures.namedPerson
        editor.addTypeNote(person.schema, text: MentionText(plain: person.words), title: person.title, frame: CGRect(x: 500, y: 100, width: 200, height: 200), id: person.id)
        let ann = editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 200, height: 200), text: "Ann"))
        let bo = editor.add(StickyNote(frame: CGRect(x: 100, y: 400, width: 200, height: 200), text: "Bo"), title: "Robert")
        for (id, name) in [(ann, "Ann Lee"), (bo, "Bo Park")] {
            editor.transact("Set Name") { $0.update(id) { $0[FieldValuesProperty.self] = FieldValues(["name": .string(name)]) } }
        }
        @MainActor func command(on id: ShapeID) throws {
            editor.selection = id
            expect(editor.beginEditing(id))
            let view = try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the editor has the keyboard")
            view.setSelectedRange(NSRange(location: view.textStorage?.length ?? 0, length: 0))
            window.pressReturn()
            window.type("/is-a ")
            expectEqual(try require(view.slashCommands?.choices).highlightedChoice?.title, "Person")
            window.pressReturn()
            window.pressEscape()
        }
        try command(on: ann)
        expectEqual(editor.document[ann]?[IsAProperty.self]?.map(\.shape), [person.id])
        expectEqual(editor.document[ann]?[TitleProperty.self], "Ann Lee", "titled by the command")
        expectEqual(editor.undoHistory.undoName, "Add Type")
        editor.undo()
        expectEqual(editor.document[ann]?[IsAProperty.self], nil)
        expectEqual(editor.document[ann]?[TitleProperty.self], nil, "the title goes with the type, in one step")
        editor.redo()
        expectEqual(editor.document[ann]?[TitleProperty.self], "Ann Lee")
        try command(on: bo)
        expectEqual(editor.document[bo]?[IsAProperty.self]?.map(\.shape), [person.id])
        expectEqual(editor.document[bo]?[TitleProperty.self], "Robert", "a title is never replaced")
    },
    test("a board written when a field named a note opens with no alert: the old schema reads as text, and the token in it is a mention in that text, a pill in its row and an edge; no check calls it wrong") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        try configureBoards(pasteboard: pasteboard)
        let person = typeNote(#"{"type": "object", "properties": {"name": {"type": "string"}}}"#, title: "Person")
        var ann = AnyShapeRecord(ShapeRecord(StickyNote(frame: CGRect(x: 0, y: 600, width: 200, height: 200), text: "Ann Lee")))
        ann[TitleProperty.self] = "Ann Lee"
        ann[IsAProperty.self] = [TypeLink(person.id)]
        let old = #"{"type": "object", "properties": {"customer": {"type": "string", "contentMediaType": "text/x-canvas-link", "contentSchema": {"$ref": "\#(FieldFixtures.uri(of: person.id))"}}}, "required": ["customer"]}"#
        let order = typeNote(old, title: "Order", frame: CGRect(x: 300, y: 0, width: 200, height: 200))
        var held = AnyShapeRecord(ShapeRecord(StickyNote(frame: CGRect(x: 300, y: 600, width: 240, height: 200), text: "Ann's order")))
        held[IsAProperty.self] = [TypeLink(order.id)]
        let token = MentionText([.mention(ann.id, label: "Ann Lee")]).stored
        held[FieldValuesProperty.self] = FieldValues(["customer": .string(token)])
        let board = BoardDocument()
        board.start(with: CanvasDocument(shapes: [person, ann, order, held]))
        let data = try board.data(ofType: boardType)
        board.close()
        let reopened = BoardDocument()
        defer { reopened.close() }
        try reopened.read(from: data, ofType: boardType)
        expect(reopened.loadReport.isEmpty, "no alert")
        let editor = reopened.editor
        let row = try require(editor.rowBook?.rows(of: held.id).first { $0.name == "customer" }, "a row customer")
        let words: RowMentions? = if case .mentioning(let said) = row.content { said } else { nil }
        expectEqual(words?.spoken, "@Ann Lee")
        expectEqual(editor.mentionPills(of: held.id).map(\.target.shape), [ann.id])
        expectEqual(try require(editor.fieldChecks).check(of: try require(editor.document[held.id])), .clean)
        expectEqual(editor.validation?.results.isEmpty, true, "nothing is wrong")
        let edges = editor.topology?.edges(of: held.id, .either).filter { $0.type != IsAEdge.id }
        expectEqual(edges?.map(\.type), [MentionEdge.id])
        expectEqual(edges?.map(\.target), [ann.id])
        editor.transact("Delete") { $0.delete([ann.id]) }
        expectEqual(editor.document[held.id]?[FieldValuesProperty.self]?["customer"], .string(token), "a note deleted leaves the text, its pill dashed")
    },
])
