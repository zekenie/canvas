import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import DetailPanel
import GitHub
import Selection
import TestKit
import TextEditing

// A stack's card with keys alone, in a window: its rows, its heading, on the card and in the panel, and the panel's list.

/// The login stack's card, headed, in a window.
@MainActor
private struct Bench {
    let desk = CardDesk()
    let window: CardWindow
    let card = ShapeID()

    init(heading: String = "New login") throws {
        desk.stacks[name("acme/shop#447")] = HandFaces.stack
        let props = StackCard(frame: CGRect(x: 100, y: 150, width: 360, height: 289), of: StackName("acme/shop#447"), heading: heading)
        window = try CardWindow(desk, file: CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(ShapeRecord(id: card, props))])))
        window.window.settle()
    }

    var editor: CanvasEditor { window.editor }
    var heading: String? { editor.document[card]?.typed(as: StackCard.self)?.props.heading }
    var opened: [String] { desk.opened.map(\.absoluteString) }

    /// The canvas's place says the row selected, where one is.
    func walk() -> KeyWalk {
        let window = window, editor = window.editor, card = card
        func item() -> ShapeItem? { editor.selectedItems.flatMap { held in editor.shapeItems(of: card).first { $0.id == held.ids.first } } }
        return KeyWalk(window.window, editor: editor, readers: [.canvas(window.canvas, selection: { editor.selectedShapeIDs.map { $0 == card ? "card" : "?" } },
                                                                        part: { item().map { ($0.id.base as? PullName)?.short ?? $0.title } ?? editor.focusedPart?.title },
                                                                        frame: {
                                                                            guard let rect = item()?.rect ?? editor.focusedPart?.rect ?? editor.selectionBounds else { return nil }
                                                                            return editor.shownFrame(ofWorld: rect, in: window.canvas)
                                                                        })], settle: .runLoop)
    }
}

@MainActor let stackKeyTests = Suite("A stack's card with keys alone", [
    test("⌥Tab goes from the card into its pull requests, ↑ and ↓ walk them, showing where each is, and Return opens the one it's on") {
        let b = try Bench()
        defer { b.window.window.close() }
        let walk = b.walk()
        walk.press(.tab)
        expectEqual(walk.focus.id, "canvas/card")
        walk.go("canvas/card/#452", by: .optionTab)
        walk.expectAxis(down: .down, up: .up, over: ["#452", "#451", "#450", "#447"].map { "canvas/card/\($0)" })
        walk.go("canvas/card/#451", by: .up)
        walk.press(.return)
        expectEqual(b.opened, ["https://github.com/acme/shop/pull/451"])
        walk.press(.escape)
        expectEqual(walk.focus.id, "canvas/card")
        walk.press(.return)
        expectEqual(b.opened.last, "https://github.com/acme/shop/pull/447")
    },
    test("a click on the heading of the card selected types it in place, over the title, as it was set; Return keeps it, in one step") {
        let b = try Bench()
        defer { b.window.window.close() }
        let h = try b.desk.harness(), id = h.stack("acme/shop#447", heading: "New login")
        h.click(at: CGPoint(x: 150, y: 119))
        expectEqual(h.editor.editingShapeID, nil, "the first click selects it")
        h.wait(600)
        h.click(at: CGPoint(x: 150, y: 119))
        expectEqual(h.editor.editingShapeID, id)
        let editing = try require(h.editor.makeEditingView()), field = try require(editing.firstResponder as? EditingTextView)
        expectEqual(field.string, "New login")
        field.insertText("New login, for everyone", replacementRange: NSRange(location: 0, length: 9))
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(h.editor.editingShapeID, nil)
        expectEqual(h.stacks.first?.props.heading, "New login, for everyone")
        expectEqual(h.editor.undoHistory.undoName, "Name Stack")
        h.editor.undo()
        expectEqual(h.stacks.first?.props.heading, "New login")
    },
    test("the heading is typed where it's drawn: after the dot while it's the person's turn, and where the rule starts when it isn't") {
        for (face, start) in [(HandFaces.stack, CGFloat(135)), (HandFaces.waitingStack, 114)] {
            let b = try Bench(), h = try b.desk.harness(), id = h.stack("acme/shop#447", heading: "New login")
            defer { b.window.window.close() }
            b.desk.stacks[name("acme/shop#447")] = face
            h.editor.beginEditing(id)
            expectEqual(h.editor.editingFrame?.minX, start)
            let rep = renderBitmap(h.editor, size: CGSize(width: 600, height: 500))
            expectEqual(has(turnBlue, rep, in: CGRect(x: 118, y: 119, width: 2, height: 2), within: 3), start == 135, "the dot stays while it's typed")
        }
    },
    test("a drag from the heading moves the card, and a heading of more than one line is one") {
        let b = try Bench(), h = try b.desk.harness(), id = h.stack("acme/shop#447", heading: "New login")
        b.window.window.close()
        h.editor.selectedShapeIDs = [id]
        h.press(at: CGPoint(x: 150, y: 119))
        h.drag(to: CGPoint(x: 190, y: 159))
        h.release()
        expectEqual(h.stacks.first?.props.frame.origin, CGPoint(x: 140, y: 140))
        expectEqual(h.editor.editingShapeID, nil)
        h.editor.beginEditing(id)
        let editing = try require(h.editor.makeEditingView()), field = try require(editing.firstResponder as? EditingTextView)
        field.insertText("Login\nand logout", replacementRange: NSRange(location: 0, length: 9))
        expectEqual(field.string, "Login and logout")
        h.editor.endEditing()
        expectEqual(h.stacks.first?.props.heading, "Login and logout")
    },
    test("its panel has the heading to type at the top, what the card says, and a list of its pull requests that opens each") {
        let b = try Bench()
        defer { b.window.window.close() }
        b.editor.selectedShapeIDs = [b.card]
        b.window.window.settle()
        let words = b.window.hosting.controls(.staticText).map { $0.label ?? $0.title ?? "" }
        expect(words.contains("acme/shop#447 stack"), "\(words)")
        for line in ["Info: Your turn", "2 of 4 merged", "Error: #451 migrations failed, 20 min"] { expect(words.contains(line), "\(line) in \(words)") }
        let rows = b.window.hosting.descendants(NSTableView.self).first
        expectEqual(rows?.numberOfRows, 4)
        expectEqual(rows?.accessibilityLabel(), "Pull requests")
        let table = try require(rows)
        b.window.window.makeFirstResponder(table)
        table.selectRowIndexes([1], byExtendingSelection: false)
        b.window.window.press(.return)
        b.window.window.settle()
        expectEqual(b.opened, ["https://github.com/acme/shop/pull/451"])
    },
    test("on the card, Return, ⇧Return and Escape end the heading with what's typed kept, the card selected and the keyboard the canvas's") {
        for key in [Chord.return, Chord(Key.return, .shift), .escape] {
            let b = try Bench()
            defer { b.window.window.close() }
            b.editor.selectedShapeIDs = [b.card]
            b.editor.beginEditing(b.card)
            b.window.window.settle()
            let field = try require(b.window.field)
            expect(b.window.window.firstResponder === field, "\(key)")
            b.window.window.type(", again")
            b.window.window.press(key)
            b.window.window.settle()
            expectEqual(b.heading, "New login, again", "\(key)")
            expectEqual(b.editor.editingShapeID, nil, "\(key)")
            expectEqual(b.editor.selectedShapeIDs, [b.card])
            expect(b.window.window.firstResponder === b.window.canvas, "\(key)")
        }
    },
    test("the heading typed in the panel is the card's, and taken away leaves the card with none") {
        let b = try Bench(heading: "")
        defer { b.window.window.close() }
        b.editor.selectedShapeIDs = [b.card]
        b.window.window.settle()
        let field = try require(b.window.hosting.descendants(NSTextField.self).first(where: \.isEditable))
        b.window.window.makeFirstResponder(field)
        b.window.window.type("New login")
        b.window.window.press(.return)
        b.window.window.settle()
        expectEqual(b.heading, "New login")
        b.editor.undo()
        expectEqual(b.heading, "")
    },
])
