import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import Engineering
import Frames
import Geometry
import LineRows
import Mentions
import Selection
import ShippedTesting
import SlashCommands
import StickyNotes
import Subboards
import SwiftUI
import TestKit
import Titles

// Making a shape, as shipped: every kind a tool places has a button of its own, a letter, an Insert item and, the engineering kit's,
// a command in the bar, and each lands with the keyboard in its own words: a note's text, a table's, a class's, a frame's or a
// subboard's name, what a reference looks for. A kind added later that lands with nothing to type fails here: it was a frame and a
// database that landed saying "Frame" and "Untitled Database" until someone found the panel (2026-12).

/// The button of the toolbar, hosted over a board's editor, that shows a tool's symbol.
@MainActor private struct ToolButtons {
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 700, height: 40), styleMask: [.titled], backing: .buffered, defer: false)

    init(_ editor: CanvasEditor) {
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ToolPicker(editor: editor))
        window.settle()
    }

    /// The controls, left to right, and what VoiceOver calls each segment.
    var controls: [NSSegmentedControl] {
        window.contentView!.descendants(NSSegmentedControl.self).sorted { $0.convert(CGPoint.zero, to: nil).x < $1.convert(CGPoint.zero, to: nil).x }
    }
    var said: [[String]] { controls.map { control in (0..<control.segmentCount).map { control.image(forSegment: $0)?.accessibilityDescription ?? "?" } } }

    /// A click on the button called `name`.
    func click(_ name: String) throws {
        for control in controls {
            guard let index = (0..<control.segmentCount).first(where: { control.image(forSegment: $0)?.accessibilityDescription == name }) else { continue }
            control.selectedSegment = index
            _ = (control.target as? NSObject)?.perform(control.action, with: control)
            return window.settle()
        }
        throw Missing(name: name)
    }

    struct Missing: Error { let name: String }
}

/// The tools that place a shape, in the toolbar's order, on a board with every kit on.
@MainActor private func placing(_ editor: CanvasEditor) -> [ToolDescriptor] {
    editor.registry.tools.filter { editor.claims(.insert($0.id)) }
}

/// The one shape on the board, and the keyboard in a text of its own (an editing view's, or a card's about it).
@MainActor private func typing(_ w: EmptyBoardWindow, _ made: String) throws -> AnyShapeRecord {
    expectEqual(w.editor.document.shapes.count, 1, made)
    let shape = try require(w.editor.document.shapes.first, made)
    let text = w.window.firstResponder as? NSTextView
    expect(text?.isEditable == true, "\(made): the keyboard is in \(String(describing: w.window.firstResponder))")
    expect(w.editor.editingShapeID == shape.id || w.editor.card != nil, "\(made): its own words")
    return shape
}

@MainActor let makingShapesShippedTests = Suite("Making a shape, shipped", [
    test("every shape has a button of its own, the kit's beside the others once it's on, and each its letter") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let bar = ToolButtons(w.editor)
        expectEqual(bar.said, [["Select", "Hand", "Note", "Subboard", "Frame", "Reference"]])
        try w.turnKitOn()
        bar.window.settle()
        expectEqual(bar.said, [["Select", "Hand", "Note", "Subboard", "Frame", "Reference"], ["Table", "Enum", "API", "Class", "Database"]])
        let walk = w.walk()
        for (key, name) in [("n", "Note"), ("b", "Subboard"), ("f", "Frame"), ("r", "Reference"),
                            ("t", "Table"), ("e", "Enum"), ("a", "API"), ("c", "Class"), ("d", "Database")] {
            walk.press(Chord(Character(key)))
            let tool = try require(w.editor.registry.tools.first { $0.id == w.editor.currentToolID })
            expectEqual(tool.label, name, "\(key)")
            walk.press(.escape)
        }
        expectEqual(Set(placing(w.editor).map(\.label)), ["Note", "Subboard", "Frame", "Reference", "Table", "Enum", "API", "Class", "Database"])
    },
    test("whatever a tool places lands with the keyboard in its own words, by its button and a click, its letter and Return, its Insert item, and beside another of its kind; what's typed is in the one step that made it") {
        let tools = try { let w = try EmptyBoardWindow(); defer { w.board.close() }; try w.turnKitOn(); return placing(w.editor) }()
        for tool in tools {
            let w = try EmptyBoardWindow()
            defer { w.board.close() }
            let editor = w.editor
            try w.turnKitOn()
            editor.undoHistory.seal()
            let walk = w.walk(), middle = editor.camera.toWorld(CGPoint(x: editor.unobscuredViewport.midX, y: editor.unobscuredViewport.midY))

            // Its button, and a click on the canvas.
            try ToolButtons(editor).click(tool.label)
            expectEqual(editor.currentToolID, tool.id, tool.label)
            w.window.makeFirstResponder(w.canvas)
            w.mouseClick(at: middle)
            let clicked = try typing(w, "\(tool.label), clicked")
            let before = editor.document[clicked.id]
            w.type("Shop", with: walk)
            if tool.label != "Reference" { expect(editor.document[clicked.id] != before, "\(tool.label): typed into") }
            if clicked.kind != StickyNote.kind, tool.label != "Reference" {
                expectEqual(editor.document[clicked.id]?[TitleProperty.self], "Shop", "\(tool.label): its name")
            }
            walk.press(.escape)
            walk.press(.escape)
            w.window.makeFirstResponder(w.canvas)
            while editor.undoHistory.undoName != "Turn On Engineering", editor.undoHistory.canUndo {
                expectEqual(editor.undoHistory.undoName, "Add \(tool.label)", "one step, and only it")
                editor.undo()
                expect(editor.document.shapes.isEmpty, "\(tool.label): made and typed into in one step")
            }

            // Its letter or its tool picked, and Return.
            editor.setTool(tool.id)
            walk.press(.return)
            _ = try typing(w, "\(tool.label), Return")
            editor.endEditing()
            editor.closeCard()
            w.window.makeFirstResponder(w.canvas)
            editor.undo()
            expect(editor.document.shapes.isEmpty, tool.label)

            // Insert ▸ it.
            editor.selectedShapeIDs = []
            expect(editor.perform(.insert(tool.id)), tool.label)
            w.window.settle()
            let inserted = try typing(w, "\(tool.label), inserted")
            editor.endEditing()
            editor.closeCard()
            w.window.makeFirstResponder(w.canvas)

            // ⇧↩ beside it (a reference left standing for nothing is no shape: there's none to be beside).
            guard editor.document[inserted.id] != nil else { continue }
            editor.selectedShapeIDs = [inserted.id]
            walk.press(Chord(Key.return, .shift))
            let beside = try require(editor.document.shapes.last)
            expectEqual(beside.kind, inserted.kind, "\(tool.label): one of its kind")
            expect(beside.id != inserted.id)
            expect((w.window.firstResponder as? NSTextView)?.isEditable == true, "\(tool.label), beside: \(String(describing: w.window.firstResponder))")
        }
    },
    test("what goes round shapes, or takes them, lands with its name typed too: Create Frame, Create Subboard and Create Database, each one step with the name") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let editor = w.editor
        try w.turnKitOn()
        let a = editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 200, height: 200), text: "a"))
        let table = editor.add(DatabaseTable(frame: CGRect(x: 400, y: 100, width: 260, height: 44), columns: DatabaseTable.starter().columns))
        editor.undoHistory.seal()
        let walk = w.walk()
        for (name, kind, run) in [("Create Frame", Frame.kind, { @MainActor in _ = editor.perform(.createFrame) }),
                                  ("Create Subboard", Subboard.kind, { @MainActor in
                                      _ = editor.slashCommands?.run("create-subboard", for: .selection([a, table]), with: SlashArguments([]))
                                  }),
                                  ("Create Database", Database.kind, { @MainActor in _ = editor.perform(.createDatabase) })] {
            let before = editor.file
            editor.selectedShapeIDs = [a, table]
            w.window.makeFirstResponder(w.canvas)
            run()
            w.window.settle()
            let made = try require(editor.document.shapes.first { $0.kind == kind }, name)
            expectEqual(editor.editingShapeID, made.id, name)
            expect((w.window.firstResponder as? NSTextView)?.accessibilityLabel() == "\(editor.registry.label(of: kind).name) name", name)
            w.type("Shop", with: walk)
            walk.press(.return)
            expectEqual(editor.document[made.id]?[TitleProperty.self], "Shop")
            expectEqual(editor.selectedShapeIDs, [made.id], "left selected, the canvas with the keyboard")
            expect(w.window.firstResponder === w.canvas)
            expectEqual(editor.undoHistory.undoName, name)
            editor.undo()
            expectEqual(editor.file, before, "\(name): one step")
        }
    },
    test("a name left empty costs nothing: Escape, Return, Tab or a click away leaves the frame, untitled, and the next key is the canvas's") {
        for leave in ["escape", "return", "tab", "click"] {
            let w = try EmptyBoardWindow()
            defer { w.board.close() }
            let walk = w.walk()
            walk.press(Chord("f"))
            walk.press(.return)
            let frame = try require(w.editor.document.shapes.first)
            expectEqual(w.editor.editingShapeID, frame.id)
            switch leave {
            case "escape": walk.press(.escape)
            case "return": walk.press(.return)
            case "tab": walk.press(.tab)
            default: w.mouseClick(at: CGPoint(x: (frame.box?.minX ?? 0) - 60, y: frame.box?.midY ?? 0))
            }
            expectEqual(w.editor.editingShapeID, nil, leave)
            expectEqual(w.editor.document[frame.id]?[TitleProperty.self], nil)
            expectEqual(w.editor.document.shapes.count, 1, "left there: \(leave)")
            w.editor.selectedShapeIDs = []
            walk.press(Chord("n"))
            expectEqual(w.editor.currentToolID, ToolID(placing: StickyNote.kind), "\(leave): N is the canvas's again")
        }
    },
])
