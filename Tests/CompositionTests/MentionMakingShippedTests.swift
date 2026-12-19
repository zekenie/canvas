import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import Colors
import Constraints
import Frames
import Geometry
import Mentions
import Selection
import ShippedTesting
import StickyNotes
import Subboards
import TestKit
import TextEditing
import Titles
import Types

// A mention of a name nothing has yet makes a note called that, as shipped, by the keys on a board's window: from a note's words on a
// new board, on one with things round the note, in a frame and in one that says what belongs in it, from an arrow's label and from a
// subboard's description; and the window's own Undo and Redo, which take the note and the words back and forth together.

extension EmptyBoardWindow {
    /// The text with the keyboard.
    fileprivate var text: MentionTextView<AnyMentionable>? { window.firstResponder as? MentionTextView<AnyMentionable> }
    fileprivate var rows: [String] { text?.picker?.list.rows.compactMap { row in row.item?.title } ?? [] }
    fileprivate func note(_ title: String) -> AnyShapeRecord? { notes.first { $0[TitleProperty.self] == title } }
    fileprivate func words(_ id: ShapeID) -> MentionText? { editor.document[id]?.typed(as: StickyNote.self)?.props.text }
    /// Whether a shape is in view whole, clear of the panels.
    fileprivate func isInView(_ box: CGRect?) -> Bool {
        guard let box else { return false }
        let corners = [editor.camera.toView(CGPoint(x: box.minX, y: box.minY)), editor.camera.toView(CGPoint(x: box.maxX, y: box.maxY))]
        return corners.allSatisfy { editor.unobscuredViewport.insetBy(dx: -1, dy: -1).contains($0) }
    }
    fileprivate func undo() { (window as? BoardWindow)?.undo(nil); window.settle() }
    fileprivate func redo() { (window as? BoardWindow)?.redo(nil); window.settle() }
    fileprivate func edit(_ id: ShapeID) {
        expect(editor.beginEditing(id))
        window.settle()
    }
    @discardableResult
    fileprivate func add<P: ShapeProps>(_ props: P, _ title: String? = nil, change: (inout ShapeRecord<P>) -> Void = { _ in }) -> ShapeID {
        var record = ShapeRecord(props)
        record[TitleProperty.self] = title
        change(&record)
        editor.transact { $0.insert(record) }
        return record.id
    }
}

private func noteRect(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: x, y: y, width: 200, height: 200) }

private func bound(_ id: ShapeID) -> ArrowTerminal { .bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false)) }

@MainActor let mentionMakingShippedTests = Suite("A mention that makes a note, shipped", [
    test("on a new board: a note, a thought, an @ and a name nothing has, Return: the note is beside it, in view, and the thought goes on") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let walk = w.walk()
        walk.press(Chord(Key.return, .shift))
        let first = try require(w.editor.editingShapeID, "a note edited")
        w.type("We still need a @", with: walk)
        expectEqual(w.text?.picker?.rows, [.empty("New note “…”")], "a new board has nothing to mention; it says what a name would do")
        w.type("Pricing page", with: walk)
        expectEqual(w.rows, ["New note “Pricing page”"])
        let before = walk.presses.count
        walk.press(.return)
        expectEqual(walk.presses.count - before, 1)
        let made = try require(w.note("Pricing page")), box = try require(made.box), from = try require(w.editor.document[first]?.box)
        expectEqual(w.notes.count, 2)
        expectEqual(w.words(made.id), "", "blank")
        expect(w.isInView(box) && w.isInView(from), "both in view: \(from), \(box)")
        // Right of it, but that the panel is over the canvas there, so left; with a wider window, right.
        expectEqual(box, from.offsetBy(dx: -(from.width + 80), dy: 0))
        expectEqual(w.editor.editingShapeID, first, "the first note is still the one typed in")
        expectEqual(w.editor.selectedShapeIDs, [first])
        w.type("before launch", with: walk)
        expectEqual(w.words(first), MentionText([.text("We still need a "), .mention(made.id, label: "Pricing page"), .text(" before launch")]))
        // The name there now is found as any is, and never made twice.
        w.type(" @pricing page", with: walk)
        expectEqual(w.rows, ["Pricing page"])
        walk.press(.return)
        expectEqual(w.notes.count, 2)
        expectEqual(w.words(first)?.mentioned, [made.id, made.id])

        let wide = try EmptyBoardWindow()
        defer { wide.board.close() }
        wide.window.setContentSize(NSSize(width: 1700, height: 900))
        wide.window.settle()
        let keys = wide.walk()
        keys.press(Chord(Key.return, .shift))
        let typed = try require(wide.editor.editingShapeID.flatMap { wide.editor.document[$0]?.box })
        wide.type("We still need a @Pricing page", with: keys)
        keys.press(.return)
        expectEqual(wide.note("Pricing page")?.box, typed.offsetBy(dx: typed.width + 80, dy: 0))
    },

    test("one Undo in the window takes the note away and gives back the words typed, Redo puts both back, and the board's own undo, once the note is left, is of the same step") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let walk = w.walk()
        walk.press(Chord(Key.return, .shift))
        let first = try require(w.editor.editingShapeID)
        w.type("See @Pricing page", with: walk)
        w.window.settle()
        walk.press(.return)
        w.window.settle()
        let made = try require(w.note("Pricing page"))
        w.undo()
        expectEqual(w.words(first), MentionText(plain: "See @Pricing page"))
        expectEqual(w.notes.map(\.id), [first])
        expect(w.text != nil, "still in the words")
        w.redo()
        expectEqual(w.note("Pricing page")?.id, made.id)
        expectEqual(w.words(first)?.mentioned, [made.id])
        w.undo()
        expectEqual(w.notes.map(\.id), [first])
        walk.press(.escape)
        expectEqual(w.editor.undoHistory.undoName, "Add Note", "the note taken back left no step")
        // Made again and left: the board's undo takes the note and gives the words back, then the note typed in goes.
        w.edit(first)
        w.type(" @Sign-up", with: walk)
        walk.press(.return)
        walk.press(.escape)
        expectEqual(w.editor.undoHistory.undoName, "New Note")
        w.editor.undo()
        expectEqual(w.notes.map(\.id), [first])
        expectEqual(w.words(first)?.plainText(), "See @Pricing page @Sign-up")
    },

    test("a note something was joined to meanwhile (an agent's arrow) stays when the words that made it are undone") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let walk = w.walk()
        walk.press(Chord(Key.return, .shift))
        let first = try require(w.editor.editingShapeID)
        w.type("See @Pricing page", with: walk)
        w.window.settle()
        walk.press(.return)
        w.window.settle()
        let made = try require(w.note("Pricing page"))
        let arrow = w.add(Arrow(start: bound(first), end: bound(made.id)))
        w.undo()
        expectEqual(w.words(first), MentionText(plain: "See @Pricing page"))
        expectEqual(w.note("Pricing page")?.id, made.id)
        expectEqual(w.editor.document[arrow]?.typed(as: Arrow.self)?.props.end, bound(made.id))
    },

    test("a frame whose type has many fields makes a note taller than a blank one: it is still over nothing") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let walk = w.walk()
        let fields = (1...14).map { "\"field\($0)\": {\"type\": \"string\"}" }.joined(separator: ", ")
        w.editor.addTypeNote("{\"type\": \"object\", \"properties\": {\(fields)}}", title: "Task", frame: noteRect(3000, 100))
        let frame = w.add(Frame(frame: CGRect(x: 0, y: 0, width: 800, height: 1400)), "Tasks") {
            $0[ConstraintsProperty.self] = ConstraintList([Constraint(says: "only tasks", query: ":is-a(\"Task\")")])
        }
        let typed = w.add(StickyNote(frame: noteRect(100, 120), text: "First ")), under = w.add(StickyNote(frame: CGRect(x: 380, y: 400, width: 260, height: 200), text: "Under"))
        w.editor.transact { _ = $0.settle([typed, under]) }
        let index = w.editor.constraintIndex
        expect(spinRunLoop(until: { index?.isSettled ?? true }, timeout: 5), "the constraints settle")
        w.edit(typed)
        w.type("@Water the plants", with: walk)
        walk.press(.return)
        let made = try require(w.note("Water the plants"))
        let laid = try require(w.editor.shapeContext.frame(of: made.id)), below = try require(w.editor.shapeContext.frame(of: under))
        expect(!laid.intersects(below), "\(laid) over \(below)")
    },

    test("with things round the note it goes to a clear spot in view, over nothing, and takes the note's color") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let walk = w.walk(), origin = w.editor.camera.toWorld(CGPoint(x: w.editor.unobscuredViewport.minX, y: w.editor.unobscuredViewport.minY))
        let typed = w.add(StickyNote(frame: noteRect(origin.x + 300, origin.y + 260), text: "Launch: ")) { $0[ColorProperty.self] = .named("blue") }
        w.add(StickyNote(frame: noteRect(origin.x + 540, origin.y + 260), text: "Right of it"))
        w.add(StickyNote(frame: noteRect(origin.x + 60, origin.y + 260), text: "Left of it"))
        let others = w.notes.compactMap(\.box)
        w.edit(typed)
        w.type("@Pricing page", with: walk)
        walk.press(.return)
        let made = try require(w.note("Pricing page")), box = try require(made.box)
        expect(!others.contains { $0.insetBy(dx: -30, dy: -30).intersects(box) }, "\(box) over one of \(others)")
        expect(w.isInView(box), "\(box)")
        expectEqual(made[ColorProperty.self], .named("blue"))
    },

    test("in a frame it stays in the frame while there's room, and a frame that says what belongs in it gets one that does") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let walk = w.walk()
        let task = w.editor.addTypeNote(TypeSchemaProperty.starter, title: "Task", frame: noteRect(2000, 100))
        let frame = w.add(Frame(frame: CGRect(x: 60, y: 60, width: 700, height: 340)), "Tasks") {
            $0[ConstraintsProperty.self] = ConstraintList([Constraint(says: "only tasks", query: ":is-a(\"Task\")")])
        }
        let typed = w.add(StickyNote(frame: noteRect(100, 120), text: "First ")) { $0[IsAProperty.self] = [TypeLink(task)] }
        w.editor.transact { _ = $0.settle([typed]) }
        expectEqual(w.editor.document[typed]?.container, frame)
        let index = w.editor.constraintIndex
        expect(spinRunLoop(until: { index?.isSettled ?? true }, timeout: 5), "the constraints settle")
        w.edit(typed)
        w.type("@Water the plants", with: walk)
        walk.press(.return)
        let made = try require(w.note("Water the plants"))
        expectEqual(made.container, frame)
        expectEqual(made[IsAProperty.self]?.map(\.shape), [task])
        w.undo()
        expect(w.note("Water the plants") == nil)
        expectEqual(w.words(typed)?.plainText(), "First @Water the plants")
    },

    test("from an arrow's label and from a subboard's description, near the label and near the subboard") {
        let w = try EmptyBoardWindow()
        defer { w.board.close() }
        let walk = w.walk()
        let a = w.add(StickyNote(frame: noteRect(60, 60), text: "Sign up")), b = w.add(StickyNote(frame: noteRect(560, 60), text: "Pay"))
        let arrow = w.add(Arrow(start: bound(a), end: bound(b)))
        w.edit(arrow)
        w.type("via @Email check", with: walk)
        expectEqual(w.rows, ["New note “Email check”"])
        walk.press(.return)
        let check = try require(w.note("Email check")?.box)
        expect(!check.intersects(noteRect(60, 60)) && !check.intersects(noteRect(560, 60)), "\(check)")
        expect(check.minY >= 160 + 40, "off the line: \(check)")
        w.undo()
        expect(w.note("Email check") == nil)
        walk.press(.escape)

        let sub = w.add(Subboard(frame: CGRect(x: 60, y: 420, width: 240, height: 160)), "Payments")
        w.editor.selection = sub
        w.window.settle()
        let box = try require(w.window.contentView?.descendants.compactMap { $0 as? MentionTextView<AnyMentionable> }.first, "its description")
        w.window.makeFirstResponder(box)
        w.type("Waits for @Refund rules", with: walk)
        expectEqual(w.rows.last, "New note “Refund rules”")
        walk.press(.return)
        let rules = try require(w.note("Refund rules"))
        expectEqual(rules.box.map { $0.intersects(CGRect(x: 60, y: 420, width: 240, height: 160)) }, false)
        expectEqual(w.editor.document[sub]?.typed(as: Subboard.self)?.props.description.mentioned, [rules.id])
        expectEqual(w.editor.selectedShapeIDs, [sub])
        expect(w.window.firstResponder === box, "the keyboard is where it was")
        w.undo()
        expect(w.note("Refund rules") == nil)
        expectEqual(w.editor.document[sub]?.typed(as: Subboard.self)?.props.description.plainText(), "Waits for @Refund rules")
    },

    test("typed through a reference's mirror: the note is beside the pill on the board shown, and the words are the original's") {
        try GalleryStage.with(dark: false, size: CGSize(width: 1000, height: 700)) { stage in
            try mirrorCheckout(stage)
            try stage.expand(["Pricing rules"])
            try stage.look(at: "Confirm", inset: CGPoint(x: 60, y: 40))
            let mirror = try stage.pill(for: "Pricing rules"), original = try stage.shape("Pricing rules"), shown = stage.editor.board
            let frame = try require(stage.editor.shapeContext.frame(of: mirror))
            stage.doubleClick(atWorld: CGPoint(x: frame.midX, y: frame.maxY - 30))
            expectEqual(stage.editor.editingStandIn, mirror)
            stage.window.type(" See @Gift cards")
            stage.window.settle()
            stage.window.pressReturn()
            let made = try require(stage.editor.document.shapes.first { $0[TitleProperty.self] == "Gift cards" }, "on the board shown")
            expectEqual(stage.editor.board, shown)
            expectEqual(made.box.map { $0.intersects(frame) }, false)
            expectEqual(stage.editor.shape(inFile: original)?.typed(as: StickyNote.self)?.props.text.mentioned.contains(made.id), true)
            expectEqual(stage.editor.editingStandIn, mirror, "still typed there")
            stage.window.settle()
            (stage.window.firstResponder as? NSTextView)?.undoManager?.undo()
            expect(stage.editor.document[made.id] == nil)
            let words = try stage.words(of: "Pricing rules")
            expect(words.hasSuffix("See @Gift cards"), words)
        }
    },
])
