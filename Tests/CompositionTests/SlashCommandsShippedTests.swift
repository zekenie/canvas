import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import FormulaFaces
import Formulas
import Frames
import LanguageModels
import Locking
import Mentions
import Publishing
import References
import Selection
import ShippedTesting
import SlashCommands
import StickyNotes
import Subboards
import TestKit
import TextEditing
import Titles
import Types

// Slash commands as shipped: Titles' `/title`, Locking's `/lock`, Publishing's `/public` and `/private`, and Frames'
// `/create-frame` and Subboards' `/create-subboard`, typed in a note's editor in the app's canvas view (Moving's
// `/move-to` and `/move-near` are MovingShippedTests'), and a thing's name typed after the `/`, which lists what the
// commands can do with it.

private let noteFrame = CGRect(x: 100, y: 100, width: 200, height: 200)

@MainActor let slashCommandsShippedTests = Suite("Slash commands, as shipped", [
    test("typed for a selection, as the command bar is, one shape of each shipped kind lists what it can take, in order; a locked note unlock alone; a mix counts each row's reach") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let state = try require(editor.slashCommands)
        let note = editor.add(StickyNote(frame: noteFrame, text: "Note"))
        let frame = editor.add(Frame(frame: CGRect(x: 400, y: 100, width: 400, height: 300)))
        let subboard = editor.add(Subboard(frame: CGRect(x: 900, y: 100, width: 240, height: 160)))
        let arrow = editor.add(Arrow(start: .free(CGPoint(x: 100, y: 600)), end: .free(CGPoint(x: 400, y: 600))))
        let reference = editor.add(Reference(frame: CGRect(x: 500, y: 600, width: 120, height: 32)))
        let locked = editor.add(StickyNote(frame: CGRect(x: 100, y: 800, width: 200, height: 200), text: "Locked"))
        editor.lock([locked])
        @MainActor func listed(_ ids: [ShapeID]) -> [String] { state.commands(for: .selection(ids)).map(\.name) }
        expectEqual(listed([note]), ["title", "lock", "private", "is-a", "color", "value", "move-to", "move-near", "create-frame", "create-subboard", "bring-to-front", "send-to-back", "bring-in-front-of", "send-behind"], "a note's text lists the same")
        expectEqual(listed([frame]), ["turn-into-subboard", "title", "lock", "private", "is-a", "color", "value", "move-to", "move-near", "create-frame", "create-subboard", "bring-to-front", "send-to-back", "bring-in-front-of", "send-behind", "constrain"], "a frame can be of a type, though it has no text, and say what it accepts")
        expectEqual(listed([subboard]), ["title", "lock", "private", "is-a", "color", "value", "move-to", "move-near", "create-frame", "create-subboard", "bring-to-front", "send-to-back", "bring-in-front-of", "send-behind", "constrain"])
        expectEqual(listed([arrow]), ["lock", "is-a", "color", "value"], "its label's list, and its color")
        expectEqual(listed([reference]), ["lock", "move-to", "move-near", "create-frame", "create-subboard", "bring-to-front", "send-to-back", "bring-in-front-of", "send-behind"])
        expectEqual(listed([locked]), ["unlock"], "a locked note only what can act on it")
        let mixed = state.commands(for: .selection([note, frame, arrow])).map { "\($0.name) \($0.shapes.count) of \($0.targetCount)" }
        expectEqual(mixed, ["lock 3 of 3", "private 2 of 3", "is-a 3 of 3", "color 3 of 3", "move-to 2 of 3", "move-near 2 of 3", "create-frame 2 of 3",
                            "create-subboard 2 of 3", "bring-to-front 2 of 3", "send-to-back 2 of 3", "bring-in-front-of 2 of 3", "send-behind 2 of 3", "turn-into-subboard 1 of 3",
                            "query 3 of 3"],
                    "the first shape's order, then what only later shapes offer; title, one shape's, left out; /query, about them all, last")
    },

    test("/lock typed on a new line of a note and entered locks it: editing ends, the line is gone from its text, Undo is Undo Lock, and the step before is the typing") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let (window, _) = windowed(editor)
        let note = editor.add(StickyNote(frame: noteFrame, text: "keep"))
        @MainActor func text() -> String? { editor.document[note]?.typed(as: StickyNote.self)?.props.text.plainText() }
        @MainActor func view() throws -> MentionTextView<AnyMentionable> {
            try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the note's editor has the keyboard")
        }
        editor.selection = note
        expect(editor.beginEditing(note))
        var editing = try view()
        expect(editing.slashCommands != nil, "the note's editor hosts slash commands")
        editing.setSelectedRange(NSRange(location: 4, length: 0))

        // Mid-line a slash is a slash.
        window.type("/")
        expect(editing.slashCommands?.picker == nil, "mid-line")
        window.pressDelete()
        // On a new line it lists what the note offers: /title, then /lock, then /private, then /is-a, then /color, then /value, then Moving's two,
        // /create-frame and /create-subboard, and Reordering's four.
        window.pressReturn()
        window.type("/")
        let picker = try require(editing.slashCommands?.picker, "the list is open")
        expectEqual(picker.listed.map(\.name), ["title", "lock", "private", "is-a", "color", "value", "move-to", "move-near", "create-frame", "create-subboard", "bring-to-front", "send-to-back", "bring-in-front-of", "send-behind"])
        expect(editing.caretListWindow === editing.slashCommands?.window)
        expect(editing.holdsKeys)
        window.type("lo")
        expectEqual(picker.highlightedCommand?.name, "lock")
        window.settle()
        window.pressReturn()
        window.settle()

        expect(editor.isLocked(note), "locked")
        expectEqual(editor.editingShapeID, nil, "editing has ended")
        expectEqual(text(), "keep\n", "the line is gone from its text, its line break is not")
        expect(editing.slashCommands?.picker == nil)
        expectEqual(editor.undoHistory.undoName, "Lock")
        expectEqual(editor.slashCommands?.commands(for: note).map(\.name), [], "a locked note offers nothing: its text, read-only, can't be typed in")

        editor.undo()
        expect(!editor.isLocked(note), "Undo Lock unlocks it")
        expectEqual(text(), "keep\n")
        expectEqual(editor.undoHistory.undoName, "Typing", "the step before it is the typing")
        editor.undo()
        expectEqual(text(), "keep")
        expectEqual(editor.undoHistory.undoName, nil)
        editor.redo()
        editor.redo()
        expect(editor.isLocked(note))

        // Unlocked and edited again, the command is offered again; a command line that isn't one stays text.
        editor.unlock([note])
        expect(editor.beginEditing(note))
        editing = try view()
        editing.setSelectedRange(NSRange(location: editing.textStorage?.length ?? 0, length: 0))
        window.type("/lock now")
        window.pressReturn()
        expect(!editor.isLocked(note), "/lock takes no arguments")
        expect(editing.string.hasSuffix("/lock now\n"))
        window.pressEscape()
        editor.undo()
    },

    test("/lock typed on a new line of an arrow's label and entered locks the arrow: the label is mention text, so it hosts commands as a note's text does; Return on any other line is a new line") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let (window, _) = windowed(editor)
        let arrow = editor.add(Arrow(start: .free(CGPoint(x: 100, y: 300)), end: .free(CGPoint(x: 500, y: 300)), text: "keep"))
        @MainActor func text() -> String? { editor.document[arrow]?.typed(as: Arrow.self)?.props.text.plainText() }
        @MainActor func view() throws -> MentionTextView<AnyMentionable> {
            try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the label's editor has the keyboard")
        }
        editor.selection = arrow
        expect(editor.beginEditing(arrow))
        let editing = try view()
        expect(editing.slashCommands != nil, "the label's editor hosts slash commands")
        editing.setSelectedRange(NSRange(location: 4, length: 0))
        window.pressReturn()
        expectEqual(text(), "keep\n", "Return is a new line")
        window.type("/")
        let picker = try require(editing.slashCommands?.picker, "the list is open")
        expectEqual(picker.listed.map(\.name), ["lock", "is-a", "color", "value"], "what an arrow offers: no title, nothing public, and Moving leaves it alone; it may be an instance of a type, it has a color and it can hold values")
        window.type("lo")
        expectEqual(picker.highlightedCommand?.name, "lock")
        window.settle()
        window.pressReturn()
        window.settle()
        expect(editor.isLocked(arrow), "locked")
        expectEqual(editor.editingShapeID, nil, "editing has ended")
        expectEqual(text(), "keep\n", "the line is gone from the label, its line break is not")
        expectEqual(editor.undoHistory.undoName, "Lock")
        editor.undo()
        expect(!editor.isLocked(arrow), "Undo Lock unlocks it")
        expectEqual(editor.undoHistory.undoName, "Typing")
    },

    test("/value on an arrow, typed in its label: a name and a value are the arrow's at once; with nothing after it the line for the next opens over the arrow") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let (window, _) = windowed(editor)
        let arrow = editor.add(Arrow(start: .free(CGPoint(x: 100, y: 300)), end: .free(CGPoint(x: 500, y: 300)), text: "ships"))
        editor.selection = arrow
        expect(editor.beginEditing(arrow))
        let editing = try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the label's editor has the keyboard")
        editing.setSelectedRange(NSRange(location: 5, length: 0))
        window.pressReturn()
        window.type("/value weight 3")
        window.pressReturn()
        window.settle()
        expectEqual((editor.document[arrow]?[FieldValuesProperty.self]?.values ?? [:]).keys.sorted(), ["weight"])
        expect(editor.card == nil)
        expectEqual(editor.editingShapeID, arrow, "editing goes on")
        expectEqual(editing.string, "ships\n")
        // Return on its row in the list, with nothing after it.
        window.type("/val")
        window.pressReturn()
        window.settle()
        expectEqual(editing.string, "ships\n")
        expectEqual(editor.inPlaceWriting?.cell, FormulaCell(arrow, "", .new))
        window.type("days 2")
        window.pressReturn()
        window.pressEscape()
        window.settle()
        expectEqual((editor.document[arrow]?[FieldValuesProperty.self]?.values ?? [:]).keys.sorted(), ["days", "weight"])
        expect(editor.card == nil)
        expect(window.firstResponder === editing, "back in the label")
        window.pressEscape()
    },

    test("with nothing typed after the / on a new line of an arrow's label, Return writes /lock and locks nothing, editing going on; a second Return locks the arrow") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let (window, _) = windowed(editor)
        let arrow = editor.add(Arrow(start: .free(CGPoint(x: 100, y: 300)), end: .free(CGPoint(x: 500, y: 300)), text: "keep"))
        editor.selection = arrow
        expect(editor.beginEditing(arrow))
        let editing = try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the label's editor has the keyboard")
        editing.setSelectedRange(NSRange(location: 4, length: 0))
        window.pressReturn()
        window.type("/")
        expectEqual(editing.slashCommands?.picker?.highlightedCommand?.name, "lock", "the first of what an arrow offers")
        window.settle()
        window.pressReturn()
        window.settle()
        expectEqual(editing.string, "keep\n/lock", "completed, as Tab does")
        expect(!editor.isLocked(arrow), "nothing ran")
        expectEqual(editor.editingShapeID, arrow, "editing goes on")
        window.pressReturn()
        window.settle()
        expect(editor.isLocked(arrow), "the second Return runs the line")
        expectEqual(editor.editingShapeID, nil, "and editing has ended")
        expectEqual(editor.undoHistory.undoName, "Lock")
    },

    test("/title Groceries typed on a new line of a note and entered names it: editing goes on, the line is gone from its text, Undo is Undo Title, and the step before is the typing; /title alone is a new line") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let (window, _) = windowed(editor)
        let note = editor.add(StickyNote(frame: noteFrame, text: "keep"))
        @MainActor func text() -> String? { editor.document[note]?.typed(as: StickyNote.self)?.props.text.plainText() }
        @MainActor func title() -> String? { editor.document[note]?[TitleProperty.self] }
        @MainActor func view() throws -> MentionTextView<AnyMentionable> {
            try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the note's editor has the keyboard")
        }
        editor.selection = note
        expect(editor.beginEditing(note))
        var editing = try view()
        editing.setSelectedRange(NSRange(location: 4, length: 0))
        window.pressReturn()
        window.type("/title Groceries")
        window.pressReturn()
        window.settle()

        expectEqual(title(), "Groceries", "named")
        expectEqual(editor.editingShapeID, note, "editing goes on")
        expectEqual(text(), "keep\n", "the line is gone from its text, its line break is not")
        expect(editing.slashCommands?.picker == nil)
        expectEqual(editor.undoHistory.undoName, "Title")

        editor.undo()
        expectEqual(title(), nil, "Undo Title takes the name away")
        expectEqual(text(), "keep\n")
        expectEqual(editor.undoHistory.undoName, "Typing", "the step before it is the typing")
        editor.undo()
        expectEqual(text(), "keep")
        expectEqual(editor.undoHistory.undoName, nil)
        editor.redo()
        editor.redo()
        expectEqual(title(), "Groceries")

        // With nothing after its name the command isn't entered: the line stays text, and Return is a new line.
        expect(editor.beginEditing(note))
        editing = try view()
        editing.setSelectedRange(NSRange(location: editing.textStorage?.length ?? 0, length: 0))
        window.type("/title ")
        window.pressReturn()
        expectEqual(title(), "Groceries", "it names nothing")
        expect(editing.string.hasSuffix("/title \n"))
        window.pressEscape()
    },

    test("/value cost 1480 typed on a new line of a plain note and entered gives it the value: editing goes on, the line is gone, the value's row is under the words, and Undo is one step; /value alone opens the line for one, and the keyboard comes back to the words as it closes") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let (window, canvas) = windowed(editor)
        let note = editor.add(StickyNote(frame: noteFrame, text: "Flights"))
        @MainActor func text() -> String? { editor.document[note]?.typed(as: StickyNote.self)?.props.text.plainText() }
        @MainActor func values() -> [String] { (editor.rowBook?.rows(of: note) ?? []).map(\.name) }
        editor.selection = note
        expect(editor.beginEditing(note))
        let editing = try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the note's editor has the keyboard")
        editing.setSelectedRange(NSRange(location: 7, length: 0))
        expect(canvas.descendants(RowsView.self).first?.isHidden != false, "nothing is under the words of a note with no value")
        window.pressReturn()
        window.type("/value cost 1480")
        window.pressReturn()
        window.settle()
        expectEqual(editor.document[note]?[FieldValuesProperty.self]?["cost"], 1480)
        expectEqual(values(), ["cost"])
        expectEqual(text(), "Flights\n", "the line is gone from its text, its line break is not")
        expectEqual(editor.editingShapeID, note, "editing goes on")
        expect(window.firstResponder === editing, "in the words")
        expectEqual(editor.undoHistory.undoName, "Add Value")
        editor.undo()
        expectEqual(values(), [], "one step")
        editor.redo()
        expectEqual(values(), ["cost"])

        // With nothing after it, the line for the next one opens over the board.
        expect(editor.beginEditing(note))
        let again = try require(window.firstResponder as? MentionTextView<AnyMentionable>)
        again.setSelectedRange(NSRange(location: again.textStorage?.length ?? 0, length: 0))
        window.type("/value ")
        window.pressReturn()
        window.settle()
        expect(editor.card != nil, "the line is open")
        expectEqual(editor.inPlaceWriting?.cell, FormulaCell(note, "", .new))
        window.type("nights 3")
        window.pressReturn()
        window.settle()
        expectEqual(values(), ["cost", "nights"])
        window.pressEscape()
        window.settle()
        expect(editor.card == nil)
        expectEqual(editor.editingShapeID, note, "editing goes on")
        expect(window.firstResponder === again, "in the words")
        expectEqual(text(), "Flights\n")
        window.pressEscape()
    },

    test("/create-frame typed on a new line of a note and entered puts a frame around it: editing ends, the line is gone from its text, the frame selected, Undo is Undo Create Frame, and the step before is the typing; /create-subboard takes it onto a new subboard's board") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let (window, _) = windowed(editor)
        let note = editor.add(StickyNote(frame: noteFrame, text: "keep"))
        @MainActor func text() -> String? { editor.file.record(note)?.typed(as: StickyNote.self)?.props.text.plainText() }
        @MainActor func view() throws -> MentionTextView<AnyMentionable> {
            try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the note's editor has the keyboard")
        }
        @MainActor func container() -> ShapeID? { editor.document.container(of: note, containingKinds: editor.registry.containingKinds) }
        editor.selection = note
        expect(editor.beginEditing(note))
        var editing = try view()
        editing.setSelectedRange(NSRange(location: 4, length: 0))
        window.pressReturn()
        window.type("/create-frame")
        window.pressReturn()
        window.settle()

        let frame = try require(container(), "in a frame")
        expectEqual(editor.document[frame]?.kind, Frame.kind)
        expectEqual(editor.document[frame]?.box, CGRect(x: 68, y: 68, width: 264, height: 264), "32 past it")
        expectEqual(editor.editingShapeID, frame, "the note's editing has ended, and the frame's name is typed")
        expectEqual(editor.selection, frame, "the frame selected")
        expectEqual(text(), "keep\n", "the line is gone from its text, its line break is not")
        window.pressEscape()
        expectEqual(editor.editingShapeID, nil)
        expectEqual(editor.undoHistory.undoName, "Create Frame")
        editor.undo()
        expectEqual(container(), nil, "Undo Create Frame takes the frame away")
        expectEqual(editor.undoHistory.undoName, "Typing", "the step before it is the typing")

        editor.selection = note
        expect(editor.beginEditing(note))
        editing = try view()
        editing.setSelectedRange(NSRange(location: editing.textStorage?.length ?? 0, length: 0))
        window.type("/create-subboard")
        window.pressReturn()
        window.settle()

        let sub = try require(editor.selection, "the subboard selected")
        expectEqual(editor.document[sub]?.kind, Subboard.kind)
        expectEqual(editor.document[sub]?.box, CGRect(origin: noteFrame.origin, size: Subboard.defaultSize))
        expectEqual(editor.file[BoardID(owner: sub)].shapes.map(\.id), [note], "the note on its board")
        expectEqual(editor.document[note], nil, "gone from the board shown")
        expectEqual(editor.editingShapeID, sub, "its name typed")
        window.pressEscape()
        expectEqual(editor.editingShapeID, nil)
        expectEqual(editor.board, .root, "the board shown stays")
        expectEqual(text(), "keep\n")
        expectEqual(editor.undoHistory.undoName, "Create Subboard")
        editor.undo()
        expect(editor.document[note] != nil, "Undo Create Subboard brings it back")
        expectEqual(editor.document[sub], nil)
    },

    test("/private typed on a new line of a note and entered makes it private, /public takes that back: one step each, named as the menu's items are, with editing going on") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let (window, _) = windowed(editor)
        let note = editor.add(StickyNote(frame: noteFrame, text: "keep"))
        @MainActor func text() -> String? { editor.document[note]?.typed(as: StickyNote.self)?.props.text.plainText() }
        @MainActor func isPrivate() -> Bool { editor.document[note]?[PrivateProperty.self] == true }
        editor.selection = note
        expect(editor.beginEditing(note))
        let editing = try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the note's editor has the keyboard")
        editing.setSelectedRange(NSRange(location: 4, length: 0))
        window.pressReturn()
        window.type("/")
        expectEqual(try require(editing.slashCommands?.picker).listed.map(\.name), ["title", "lock", "private", "is-a", "color", "value", "move-to", "move-near", "create-frame", "create-subboard", "bring-to-front", "send-to-back", "bring-in-front-of", "send-behind"], "public, as every note starts: /private, not /public")
        window.type("private")
        window.pressReturn()
        window.settle()
        expect(isPrivate(), "private")
        expectEqual(editor.editingShapeID, note, "editing goes on")
        expectEqual(text(), "keep\n", "the line is gone from its text")
        expectEqual(editor.undoHistory.undoName, "Make Private")
        window.type("/")
        expectEqual(try require(editing.slashCommands?.picker).listed.map(\.name), ["title", "lock", "public", "is-a", "color", "value", "move-to", "move-near", "create-frame", "create-subboard", "bring-to-front", "send-to-back", "bring-in-front-of", "send-behind"], "private: /public, not /private")
        window.type("public")
        window.pressReturn()
        window.settle()
        expect(!isPrivate(), "public again")
        expectEqual(editor.undoHistory.undoName, "Make Public")
        editor.undo()
        expect(isPrivate(), "undone")
        window.pressEscape()
    },

    test("/idea typed on a new line of a note lists what can be done with Idea: is-a Idea, the type, and move-near and send-behind Idea, the note; Return runs the first, and once the note is an Idea the list has the note's rows alone") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        let (window, _) = windowed(editor)
        let idea = editor.addTypeNote(TypeSchemaProperty.starter, title: "Idea", frame: CGRect(x: 900, y: 100, width: 200, height: 200))
        let note = editor.add(StickyNote(frame: noteFrame, text: "keep"))
        @MainActor func text() -> String? { editor.document[note]?.typed(as: StickyNote.self)?.props.text.plainText() }
        @MainActor func view() throws -> MentionTextView<AnyMentionable> {
            try require(window.firstResponder as? MentionTextView<AnyMentionable>, "the note's editor has the keyboard")
        }
        editor.selection = note
        expect(editor.beginEditing(note))
        let editing = try view()
        editing.setSelectedRange(NSRange(location: 4, length: 0))
        window.pressReturn()
        window.type("/idea")
        let list = try require(editing.slashCommands?.picker, "the list")
        expectEqual(list.rows.compactMap(\.item?.title), ["is-a Idea", "move-near Idea", "send-behind Idea"],
                    "the type, then the note it is, in the commands' order; not bring-in-front-of, since the note is in front already")
        window.pressReturn()
        window.settle()
        expectEqual(editor.document[note]?[IsAProperty.self]?.map(\.shape), [idea], "an Idea")
        expectEqual(editor.undoHistory.undoName, "Add Type")
        expectEqual(editor.editingShapeID, note, "editing goes on")
        expectEqual(text(), "keep\n", "the line is gone from its text")

        window.type("/idea")
        expectEqual(editing.slashCommands?.picker?.rows.compactMap(\.item?.title), ["move-near Idea", "send-behind Idea"], "a note is never twice a type")
        let before = editor.document[note]?.box
        window.pressReturn()
        window.settle()
        expect(editor.document[note]?.box != before, "moved beside Idea")
        expectEqual(editor.undoHistory.undoName, "Move")
        window.pressEscape()
    },

    test("a name typed after / on a board of 10,000 notes: the commands that take a shape are asked of the best few names alone, so a keystroke in a note, and in the bar for every shape, costs what a search does") {
        var shapes: [AnyShapeRecord] = [typeNote(TypeSchemaProperty.starter, title: "Idea", frame: CGRect(x: 0, y: -400, width: 200, height: 160))]
        for (index, name) in ["Ideas", "Backlog", "Done"].enumerated() {
            var frame = ShapeRecord(Frame(frame: CGRect(x: CGFloat(index) * 700, y: -1200, width: 600, height: 500)))
            frame[TitleProperty.self] = name
            shapes.append(AnyShapeRecord(frame))
        }
        for n in 0..<10_000 {
            var note = ShapeRecord(StickyNote(frame: CGRect(x: CGFloat(n % 100) * 240, y: CGFloat(n / 100) * 240, width: 200, height: 200),
                                              text: MentionText(plain: "words \(n)")))
            note[TitleProperty.self] = n % 10 == 0 ? "Idea \(n)" : "Note \(n)"
            shapes.append(AnyShapeRecord(note))
        }
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(shapes: shapes), scheduler: ManualScheduler(), pasteboard: pasteboard,
                                               model: ScriptedLanguageModel())
        let (window, canvas) = windowed(editor)
        editor.viewportDidResize(to: CGSize(width: 800, height: 600))
        @MainActor func slowest(_ typed: String) -> Double {
            typed.map { character in
                let took = threadCPUTime { window.type(String(character)) }.components
                return Double(took.seconds) * 1000 + Double(took.attoseconds) / 1e15
            }.max() ?? 0
        }

        let note = try require(editor.document.shapes.first { $0[TitleProperty.self] == "Note 1" }?.id)
        editor.selection = note
        expect(editor.beginEditing(note))
        window.pressReturn()
        window.type("/")
        let inNote = slowest("idea")
        let typing = try require((window.firstResponder as? MentionTextView<AnyMentionable>)?.slashCommands)
        expectEqual(typing.picker?.rows.prefix(3).compactMap(\.item?.title), ["is-a Idea", "move-near Idea", "send-behind Idea"])
        window.pressEscape()
        window.pressEscape()

        editor.selectedShapeIDs = []
        window.makeFirstResponder(canvas)
        window.type("/")
        let inBar = slowest("i")
        expect(editor.slashBar?.typing?.picker?.rows.isEmpty == false)
        print("  /idea on 10,000 notes: the slowest key in a note \(String(format: "%.1f", inNote)) ms (budget \(slashKeyBudget)), the first in the bar for every shape \(String(format: "%.1f", inBar)) ms (budget \(slashEverythingKeyBudget))")
        expect(inNote < slashKeyBudget, "a key in a note took \(inNote) ms")
        expect(inBar < slashEverythingKeyBudget, "the first key in the bar for every shape took \(inBar) ms")
        window.pressEscape()
        window.pressEscape()
    },
])

/// The most a key typed after a `/` in a note may take on a board of 10,000 notes, in milliseconds of the thread's CPU
/// time, debug build: one search by name and a few of the commands' rules (some 25 ms). Before the search went by name a
/// key there took 165 ms, each command searching the board and asking its rule until it had a few.
private let slashKeyBudget = 60.0

/// The same for the first key in the bar for every shape (some 570 ms): what a frame among the best few names costs
/// `/move-to`'s rule, which asks whether all 10,000 can be dropped into it as one block (`Drop`, a pass over every shape),
/// as the `@` picker on its line asks of each frame it lists. Before the search went by name it was 29 seconds, the rule
/// asked of every shape the letter matched.
private let slashEverythingKeyBudget = 1_500.0
