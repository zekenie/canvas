import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import Colors
import CoreGraphics
import Frames
import LanguageModels
import Locking
import Mentions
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

// The command bar as shipped: `/` on the canvas with shapes selected opens a line under them, where a
// slash command is typed for them and run on them with Return, in the app's canvas view. Its field is
// Mentions' text, so a pill typed in it is a shape a command takes: `/move-to @Groceries`.

/// The shipped plugins in an editor over an empty board, in the app's canvas view in an unshown window,
/// the canvas with the keyboard, the test's own pasteboard (`ShippedPlugins.pasteboard`).
@MainActor private final class ShippedBar {
    let editor: CanvasEditor
    let window: NSWindow
    let canvas: CanvasView

    init(model: ScriptedLanguageModel = ScriptedLanguageModel()) {
        editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: model)
        (window, canvas) = windowed(editor)
        window.makeFirstResponder(canvas)
    }

    var bar: SlashBar? { editor.slashBar }
    var field: EditingTextView? { bar?.field }
    var typing: SlashCommandTyping? { bar?.typing }
    var listed: [String] { typing?.picker?.listed.map(\.name) ?? [] }
    var rows: [String] {
        typing?.picker?.rows.compactMap(\.item).map { item in item.detail.map { "\(item.title) (\($0))" } ?? item.title } ?? []
    }

    func note(_ x: CGFloat, _ y: CGFloat, _ text: MentionText = "") -> ShapeID {
        editor.add(StickyNote(frame: CGRect(x: x, y: y, width: 200, height: 200), text: text))
    }

    /// The bar's field, Mentions' text view.
    var mentionField: MentionTextView<AnyMentionable>? { field as? MentionTextView<AnyMentionable> }
    /// What the field's `@` picker lists, in order.
    var pickerTargets: [ShapeID] { mentionField?.picker?.rows.compactMap(\.candidate?.id) ?? [] }
    func box(_ id: ShapeID) -> CGRect? { editor.file.record(id)?.box }
    func container(of id: ShapeID) -> ShapeID? { editor.document.container(of: id, containingKinds: editor.registry.containingKinds) }

    /// `/` on the canvas, the canvas with the keyboard.
    func slash() {
        window.makeFirstResponder(canvas)
        window.type("/")
    }
}

@MainActor let slashBarShippedTests = Suite("The command bar, as shipped", [
    test("a command is typed as a person says it: with spaces for its hyphens, its words the other way round, or a typo in it; Return runs the one lit, and a line of words runs nothing") {
        let s = ShippedBar()
        let milk = s.note(100, 100, "Buy milk")
        s.editor.selection = milk
        for (typed, first) in [("create sub", "create-subboard"), ("subboard create", "create-subboard"), ("createsubbaord", "create-subboard"), ("move to", "move-to"),
                               ("snedback", "send-to-back"), ("bring frotn", "bring-to-front"), ("is a", "is-a"), ("lokc", "lock"), ("add value", "value"), ("formula", "value")] {
            s.slash()
            s.window.type(typed)
            let listed = s.listed
            expect(listed.contains(first), "\(typed): \(listed)")
            if typed != "bring frotn" { expectEqual(listed.first, first, typed) }
            s.window.pressEscape()
            s.window.pressEscape()
        }
        s.slash()
        s.window.type("and so on")
        expectEqual(s.listed, [])
        s.window.pressEscape()
        s.window.pressEscape()
        s.slash()
        s.window.type("create subb")
        s.window.pressReturn()
        s.window.settle()
        expectEqual(s.editor.undoHistory.undoName, "Create Subboard")
        expect(s.editor.file.record(milk) != nil && s.editor.document[milk] == nil, "the note is on the new subboard's board")
    },
    test("/is-a with a new type's name makes it, however near a type there is: the near one is listed, never lit; an @ has New note first, over a title that is only near") {
        for (typed, near) in [("Reviewer", nil), ("Engineer", nil), ("Contract", "Contact"), ("Line Order", "Order Line")] as [(String, String?)] {
            let s = ShippedBar()
            for (index, title) in ["Review", "Engine", "Contact", "Order Line"].enumerated() {
                _ = s.editor.addTypeNote(TypeSchemaProperty.starter, title: title, frame: CGRect(x: 900 + CGFloat(index) * 250, y: 100, width: 200, height: 200))
            }
            let note = s.note(100, 100, "")
            s.editor.selection = note
            s.slash()
            s.window.type("is-a \(typed)")
            expectEqual(s.typing?.choices?.listed.map(\.title), [near, "New type “\(typed)”"].compactMap { $0 }, typed)
            s.window.pressReturn()
            s.window.settle()
            let type = try require(s.editor.document[note]?[IsAProperty.self]?.first?.shape, typed)
            expectEqual(s.editor.document[type]?[TitleProperty.self], typed)
            s.editor.endEditing()

            s.editor.undo()
            s.editor.selection = note
            expect(s.editor.beginEditing(note))
            s.window.type("ask @\(typed)")
            let rows = try require((s.window.firstResponder as? MentionTextView<AnyMentionable>)?.picker?.rows, typed)
            expectEqual(rows.compactMap(\.candidate?.appearance.label), [near].compactMap { $0 }, typed)
            if case .new(_, let called)? = rows.first { expectEqual(called, typed) } else { expect(false, "New note is first: \(rows)") }
        }
    },
    test("/constraints finds constrain") {
        let s = ShippedBar()
        _ = s.note(100, 100, "Buy milk")
        s.slash()
        s.window.type("constraints")
        expectEqual(s.listed, ["constrain"])
    },
    test("/query: with nothing selected / opens for every note, query last; Return asks the model and selects what its query finds, the bar gone; on those two it narrows them; on one it isn't offered") {
        let model = ScriptedLanguageModel()
        let s = ShippedBar(model: model)
        let milk = s.note(100, 100, "Buy milk"), eggs = s.note(400, 100, "Buy eggs")
        _ = s.note(700, 100, "Call Sam")
        s.slash()
        expect(s.bar?.isOpen == true, "nothing selected: every note")
        expectEqual(s.bar?.label, "All shapes")
        expectEqual(s.listed, ["bulk-create", "lock", "private", "is-a", "color", "move-to", "move-near", "create-frame", "create-subboard", "bring-to-front", "send-to-back", "bring-in-front-of", "send-behind", "constrain", "query"],
                    "what makes something first, /bulk-create, then what three notes offer, then what's asked of the board: /constrain, /query")
        model.queue(#":contains("buy")"#)
        s.window.type("query the shopping")
        s.window.pressReturn()
        expect(s.bar?.isWaiting == true, "it waits for the model")
        expect(spinRunLoop(until: { s.bar?.isOpen != true }), "and closes once it has selected")
        expectEqual(s.editor.selectedShapeIDs, [milk, eggs])
        expectEqual(s.editor.announcements.last, "2 shapes selected")
        expect(message(of: model.requests.last).contains("Nothing is selected."), "asked as --ask asks")
        s.slash()
        model.queue(#":contains("milk")"#)
        s.window.type("query the milk one")
        s.window.pressReturn()
        expect(spinRunLoop(until: { s.bar?.isOpen != true }))
        expectEqual(s.editor.selectedShapeIDs, [milk], "narrowed")
        expect(message(of: model.requests.last).contains("The question picks out some of the selected shapes"))
        s.slash()
        expect(!s.listed.contains("query"), "one note: no /query")
        expectEqual(s.editor.undoHistory.undoName, nil, "selecting is no step")
    },

    test("/constrain with nothing selected names the board it is about, the root by the file's name; /query keeps All shapes; a selection is as ever") {
        let s = ShippedBar()
        s.editor.nameRoot("Plans")
        let note = s.note(100, 100, "Buy milk")
        _ = s.note(400, 100, "Buy eggs")
        s.slash()
        expectEqual(s.bar?.label, "All shapes")
        s.window.type("constrain")
        expectEqual(s.bar?.label, "Plans", "the root's list, by the file's name")
        expectEqual(s.editor.card?.view.superview?.superview?.accessibilityLabel(), "Command for Plans")
        s.window.pressEscape()
        s.window.pressEscape()
        s.slash()
        s.window.type("query")
        expectEqual(s.bar?.label, "All shapes", "/query is about the shapes")
        s.window.pressEscape()
        s.window.pressEscape()
        s.editor.selection = note
        s.slash()
        s.window.type("constrain")
        expectEqual(s.bar?.label, "Note", "a selection: its shape, as VoiceOver calls it")
    },

    test("a note selected: / lists what the bar can run on it, col and Return open the colors, bl and Return color it blue in one step, the bar gone and the canvas with the keyboard") {
        let s = ShippedBar()
        let note = s.note(100, 100, "Groceries")
        s.editor.selection = note
        s.slash()
        expect(s.bar?.isOpen == true)
        expectEqual(s.listed, ["title", "lock", "private", "is-a", "color", "value", "move-to", "move-near", "create-frame", "create-subboard", "bring-to-front", "send-to-back", "bring-in-front-of", "send-behind"], "Moving's two, then Create Frame's and Create Subboard's, then Reordering's four")
        s.window.type("col")
        s.window.pressReturn()
        expectEqual(s.field?.string, "/color ")
        expect(s.typing?.choices != nil, "the colors")
        s.window.type("bl")
        s.window.pressReturn()
        expect(s.bar?.isOpen != true)
        expect(s.window.firstResponder === s.canvas)
        expectEqual(s.editor.document[note]?.ownColor, .blue)
        expectEqual(s.editor.selection, note)
        expectEqual(s.editor.undoHistory.undoName, "Change Color")
        s.editor.undo()
        expectEqual(s.editor.document[note]?.ownColor, nil)
    },

    test("two notes and a frame selected: /color's pick colors all three in one step; a note and a reference list it as color · 1 of 2, a reference having no color") {
        let s = ShippedBar()
        let shapes = [s.note(100, 100, "one"), s.note(320, 100, "two"),
                      s.editor.add(Frame(frame: CGRect(x: 100, y: 400, width: 500, height: 300)), title: "Group")]
        s.editor.selectedShapeIDs = shapes
        s.slash()
        s.window.type("color")
        s.window.pressReturn()
        s.window.type("teal")
        s.window.pressReturn()
        expect(s.bar?.isOpen != true)
        expectEqual(shapes.map { s.editor.document[$0]?.ownColor }, [.teal, .teal, .teal])
        expectEqual(s.editor.undoHistory.undoName, "Change Color")
        s.editor.undo()
        expectEqual(shapes.map { s.editor.document[$0]?.ownColor }, [nil, nil, nil], "one step")

        let reference = s.editor.add(Reference(frame: CGRect(x: 700, y: 100, width: 120, height: 32)))
        s.editor.selectedShapeIDs = [shapes[0], reference]
        s.slash()
        expect(s.rows.contains("color (color · 1 of 2)"), "\(s.rows)")
    },

    test("ten notes selected: /is-a feat lists New type “Feat”, and Return puts one type note beside them, makes all ten Feats in one step and edits the new note's name, the bar gone") {
        let s = ShippedBar()
        let notes = (0..<10).map { index in s.note(100 + CGFloat(index % 5) * 240, 100 + CGFloat(index / 5) * 240, MentionText(plain: "Note \(index)")) }
        s.editor.selectedShapeIDs = notes
        s.slash()
        s.window.type("is-a feat")
        expectEqual(s.typing?.choices?.listed.map(\.title), ["New type “Feat”"], "no type is called that: the new one, alone and highlighted")
        s.window.pressReturn()
        expect(s.bar?.isOpen != true, "the bar closed before it ran")
        let feat = try require(s.editor.document.shapes.map(\.id).first { !notes.contains($0) }, "the new note")
        expectEqual(s.editor.document[feat]?[TitleProperty.self], "Feat")
        expect(notes.allSatisfy { s.editor.document[$0]?[IsAProperty.self]?.map(\.shape) == [feat] }, "all ten are Feats")
        expectEqual(s.editor.editingShapeID, feat, "the new type is edited, as a placed note is")
        expectEqual(s.editor.undoHistory.undoName, "New Type")
        s.editor.endEditing()
        s.editor.undo()
        expectEqual(s.editor.document[feat], nil, "one step: the note goes")
        expect(notes.allSatisfy { s.editor.document[$0]?[IsAProperty.self] == nil }, "and the ten links")
    },

    test("a frame selected: / lists turn-into-subboard first, and Return turns it into a subboard whose board holds what it held, one step") {
        let s = ShippedBar()
        var frameRecord = ShapeRecord(Frame(frame: CGRect(x: 100, y: 100, width: 600, height: 400)))
        frameRecord[TitleProperty.self] = "Sprint"
        let frame = frameRecord.id
        s.editor.transact { $0.insert(frameRecord) }
        let a = s.note(130, 150, "One"), b = s.note(400, 150, "Two")
        s.editor.put([a, b], in: frame)
        s.editor.selection = frame
        s.slash()
        expectEqual(s.listed.first, "turn-into-subboard", "typeable nowhere before: a frame has no text")
        s.window.type("turn")
        s.window.pressReturn()
        expect(s.bar?.isOpen != true)
        expectEqual(s.editor.document[frame]?.kind, Subboard.kind)
        expectEqual(Set(s.editor.file[BoardID(owner: frame)].shapes.map(\.id)), [a, b])
        expectEqual(s.editor.undoHistory.undoName, "Turn into Subboard")
        s.editor.undo()
        expectEqual(s.editor.document[frame]?.kind, Frame.kind)
    },

    test("a locked note selected: / lists unlock alone, and Return unlocks it in one step, Unlock") {
        let s = ShippedBar()
        let note = s.note(100, 100, "Locked away")
        s.editor.lock([note])
        s.editor.selection = note
        s.slash()
        expectEqual(s.listed, ["unlock"])
        s.window.pressReturn()
        expect(!s.editor.isLocked(note))
        expectEqual(s.editor.undoHistory.undoName, "Unlock")
    },

    test("with nothing typed after the /, Return writes the first row and runs nothing: with nothing selected /bulk-create, which says the board and waits for its titles, and on a frame /turn-into-subboard, still a frame; a second Return runs the line") {
        let s = ShippedBar()
        let notes = [s.note(100, 100, "one"), s.note(400, 100, "two")]
        s.slash()
        expectEqual(s.bar?.label, "All shapes")
        expectEqual(s.listed.first, "bulk-create")
        s.editor.nameRoot("Plans")
        s.window.pressReturn()
        expect(s.bar?.isOpen == true, "the bar stays")
        expectEqual(s.field?.string, "/bulk-create ", "completed, as Tab does")
        expectEqual(s.bar?.label, "Plans", "it makes notes on this board, and acts on none that's there")
        s.window.pressReturn()
        expect(s.bar?.isOpen == true && !s.editor.isPlacingLater, "with no titles it runs nothing")
        s.window.pressEscape()
        s.window.pressEscape()
        expectEqual(s.editor.undoHistory.undoName, nil, "no step")
        s.slash()
        s.window.type("lock")
        s.window.pressReturn()
        expect(s.bar?.isOpen != true)
        expect(notes.allSatisfy { s.editor.isLocked($0) }, "a command typed by name, run on every note")
        expectEqual(s.editor.undoHistory.undoName, "Lock")
        s.editor.undo()

        let frame = s.editor.add(Frame(frame: CGRect(x: 100, y: 500, width: 600, height: 400)), title: "Sprint")
        s.editor.selection = frame
        s.slash()
        expectEqual(s.listed.first, "turn-into-subboard")
        s.window.pressReturn()
        expectEqual(s.field?.string, "/turn-into-subboard")
        expectEqual(s.editor.document[frame]?.kind, Frame.kind, "still a frame")
        s.window.pressReturn()
        expect(s.bar?.isOpen != true)
        expectEqual(s.editor.document[frame]?.kind, Subboard.kind)
        expectEqual(s.editor.undoHistory.undoName, "Turn into Subboard")
    },

    test("three notes selected: /move-to @ lists the titled frames and subboards that take all three, nearest first, not a frame too small for them; Return picks Groceries, a second moves the three into it as one block, 40 in, one step, and Undo Move takes it back") {
        let s = ShippedBar()
        let notes = [s.note(100, 100, "one"), s.note(320, 100, "two"), s.note(100, 320, "three")]
        let groceries = s.editor.add(Frame(frame: CGRect(x: 600, y: 100, width: 600, height: 500)), title: "Groceries")
        s.editor.add(Frame(frame: CGRect(x: 100, y: 700, width: 300, height: 300)), title: "Tiny")
        let plans = s.editor.add(Subboard(frame: CGRect(x: 1400, y: 100, width: 240, height: 160)), title: "Plans")
        s.editor.add(Frame(frame: CGRect(x: 600, y: 1400, width: 600, height: 500)))
        s.editor.selectedShapeIDs = notes
        s.slash()
        expect(s.listed.contains("move-to") && s.listed.contains("move-near"))
        s.window.type("move-to @")
        expectEqual(s.pickerTargets, [groceries, plans], "Tiny is nearer but too small for the three, and the frame with no title has no name")
        s.window.pressReturn()
        expect(s.mentionField?.picker == nil, "Return picked Groceries")
        expect(s.bar?.isOpen == true)
        s.window.pressReturn()
        expect(s.bar?.isOpen != true, "the bar closed before it ran")
        expectEqual(notes.map { s.box($0)?.origin }, [CGPoint(x: 640, y: 140), CGPoint(x: 860, y: 140), CGPoint(x: 640, y: 360)],
                    "one block, 40 in from the frame's top-left, each where it was to the others")
        expectEqual(notes.map(s.container(of:)), [groceries, groceries, groceries])
        expectEqual(s.editor.selectedShapeIDs, notes, "the selection kept")
        expect(s.window.firstResponder === s.canvas)
        expectEqual(s.editor.undoHistory.undoName, "Move")
        s.editor.undo()
        expectEqual(notes.map { s.box($0)?.origin }, [CGPoint(x: 100, y: 100), CGPoint(x: 320, y: 100), CGPoint(x: 100, y: 320)], "all three back in one step")
    },

    test("two notes selected: /move-near @mil puts them beside Milk as one block, 80 away, kept where they were to each other") {
        let s = ShippedBar()
        let one = s.note(100, 100, "one"), two = s.note(320, 100, "two")
        let milk = s.note(100, 1000, "Milk")
        s.editor.selectedShapeIDs = [one, two]
        s.slash()
        s.window.type("move-near @mil")
        expectEqual(s.pickerTargets.first, milk)
        s.window.pressReturn()
        s.window.pressReturn()
        let beside = try require(s.box(milk)), first = try require(s.box(one)), second = try require(s.box(two))
        expectEqual(first.origin, CGPoint(x: beside.maxX + 80, y: beside.midY - 100), "the block's left edge 80 off, centered on Milk")
        expectEqual(second.minX - first.minX, 220)
        expectEqual(second.minY, first.minY)
        expectEqual(s.editor.undoHistory.undoName, "Move")
    },

    test("two notes selected: /move-to @pla moves them onto the subboard's board, and the window goes after them, both selected there") {
        let s = ShippedBar()
        let notes = [s.note(100, 100, "one"), s.note(320, 100, "two")]
        let plans = s.editor.add(Subboard(frame: CGRect(x: 1400, y: 100, width: 240, height: 160)), title: "Plans")
        s.editor.selectedShapeIDs = notes
        s.slash()
        s.window.type("move-to @pla")
        expectEqual(s.pickerTargets, [plans])
        s.window.pressReturn()
        s.window.pressReturn()
        expectEqual(Set(s.editor.file[BoardID(owner: plans)].shapes.map(\.id)), Set(notes), "both on the subboard's board")
        expectEqual(s.editor.board, BoardID(owner: plans), "the window shows the board they went to")
        expectEqual(s.editor.selectedShapeIDs, notes)
        expectEqual(s.editor.undoHistory.undoName, "Move")
        s.editor.undo()
        expectEqual(s.editor.board, .root, "Undo Move shows the board it was made on")
        expect(notes.allSatisfy { s.editor.document[$0] != nil }, "and brings them back")
    },

    test("two notes and the arrow between them selected: move-to acts on the notes, 2 of 3, and the arrow rides along, both its ends following") {
        let s = ShippedBar()
        let one = s.note(100, 100, "one"), two = s.note(500, 100, "two")
        let groceries = s.editor.add(Frame(frame: CGRect(x: 100, y: 500, width: 800, height: 500)), title: "Groceries")
        func bound(_ id: ShapeID) -> ArrowTerminal {
            .bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false))
        }
        let arrow = s.editor.add(Arrow(start: bound(one), end: bound(two)))
        let before = try require(s.editor.shapeContext.geometry(of: arrow)?.bounds)
        s.editor.selectedShapeIDs = [one, two, arrow]
        s.slash()
        expectEqual(s.rows.first { $0.hasPrefix("move-to") }, "move-to (@frame or subboard · 2 of 3)", "an arrow has no box to move")
        s.window.type("move-to @gro")
        s.window.pressReturn()
        s.window.pressReturn()
        expectEqual([one, two].map(s.container(of:)), [groceries, groceries])
        let moved = try require(s.box(one)).origin
        let delta = CGPoint(x: moved.x - 100, y: moved.y - 100)
        let after = try require(s.editor.shapeContext.geometry(of: arrow)?.bounds)
        expectEqual(after.origin, CGPoint(x: before.minX + delta.x, y: before.minY + delta.y), "the arrow went with its ends")
        expectEqual(after.size, before.size)
        expectEqual(s.editor.undoHistory.undoName, "Move")
    },

    test("three notes selected: /frame lists create-frame, and Return puts a frame around the three, holding them, selected, the caret in its name, in one step, Create Frame, the bar gone first; Undo takes it back") {
        let s = ShippedBar()
        let notes = [s.note(100, 100, "one"), s.note(320, 100, "two"), s.note(100, 320, "three")]
        s.editor.selectedShapeIDs = notes
        s.slash()
        s.window.type("frame")
        expectEqual(s.listed.first, "create-frame", "found by what it makes")
        s.window.pressReturn()
        expect(s.bar?.isOpen != true, "the bar closed before it ran")
        let frame = try require(s.editor.selection, "the frame selected")
        expectEqual(s.editor.document[frame]?.kind, Frame.kind)
        expectEqual(s.box(frame), CGRect(x: 68, y: 68, width: 484, height: 484), "32 past the three")
        expectEqual(notes.map(s.container(of:)), [frame, frame, frame])
        expectEqual(notes.map { s.box($0)?.origin }, [CGPoint(x: 100, y: 100), CGPoint(x: 320, y: 100), CGPoint(x: 100, y: 320)], "where they were")
        s.window.type("Sprint")
        s.window.pressReturn()
        expectEqual(s.editor.document[frame]?[TitleProperty.self], "Sprint", "typed as it landed")
        expect(s.window.firstResponder === s.canvas)
        expectEqual(s.editor.undoHistory.undoName, "Create Frame")
        s.editor.undo()
        expectEqual(notes.map(s.container(of:)), [nil, nil, nil])
        expectEqual(s.editor.selectedShapeIDs, notes)
    },

    test("two notes and the arrow between them selected: create-subboard acts on the notes, 2 of 3; Return puts a subboard at their top-left corner holding them and the arrow on its board, selected, the caret in its name, the board shown staying, one step, Create Subboard") {
        let s = ShippedBar()
        let one = s.note(100, 100, "one"), two = s.note(500, 100, "two")
        let other = s.note(900, 100, "other")
        func bound(_ id: ShapeID) -> ArrowTerminal {
            .bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false))
        }
        let arrow = s.editor.add(Arrow(start: bound(one), end: bound(two)))
        s.editor.selectedShapeIDs = [one, two, arrow]
        s.slash()
        expectEqual(s.rows.first { $0.hasPrefix("create-subboard") }, "create-subboard (2 of 3)", "an arrow has no box to take")
        s.window.type("create-sub")
        s.window.pressReturn()
        expect(s.bar?.isOpen != true, "the bar closed before it ran")
        let sub = try require(s.editor.selection, "the subboard selected")
        expectEqual(s.editor.document[sub]?.kind, Subboard.kind)
        expectEqual(s.editor.document[sub]?[TitleProperty.self], nil, "untitled until it's typed")
        expectEqual(s.box(sub), CGRect(x: 100, y: 100, width: 240, height: 160), "at their top-left corner")
        expectEqual(s.editor.document.shapes.map(\.id), [sub, other], "the notes and the arrow are gone from the board shown")
        expectEqual(Set(s.editor.file[BoardID(owner: sub)].shapes.map(\.id)), [one, two, arrow], "onto its board")
        expectEqual(s.box(one)?.origin, CGPoint(x: 100, y: 100), "where it was")
        expectEqual(s.editor.board, .root)
        s.window.type("Checkout")
        s.window.pressReturn()
        expectEqual(s.editor.document[sub]?[TitleProperty.self], "Checkout")
        expect(s.window.firstResponder === s.canvas)
        expectEqual(s.editor.undoHistory.undoName, "Create Subboard")
        s.editor.undo()
        expectEqual(Set(s.editor.document.shapes.map(\.id)), [one, two, other, arrow], "Undo brings all three back")
        expectEqual(s.editor.document[sub], nil)
    },

    test("a note being edited keeps its own /: on a new line it lists in the note, and no bar opens") {
        let s = ShippedBar()
        let note = s.note(100, 100, "keep")
        s.editor.selection = note
        expect(s.editor.beginEditing(note))
        let editing = try require(s.window.firstResponder as? MentionTextView<AnyMentionable>, "the note's editor has the keyboard")
        editing.setSelectedRange(NSRange(location: 4, length: 0))
        s.window.pressReturn()
        s.window.type("/")
        expect(editing.slashCommands?.picker != nil, "the note's own list")
        expect(s.bar?.isOpen != true, "and no bar")
        s.window.pressEscape()
        s.editor.endEditing()
    },
])

/// A request's one user message.
private func message(of request: ModelRequest?) -> String { request?.messages.first?.text ?? "" }
