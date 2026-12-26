import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import CoreGraphics
import Geometry
import Neighbors
import References
import Selection
import TestKit
import TextEditing

// ⌘ and a number as shipped, in a board's window with real keys: from a note to the pill its arrow goes into, to what the pill stands for
// on another board, and all the way back, with ⌘ held throughout and no pointer.

extension NestedWindow {
    /// The keys held in the window from now on, as the monitor tells the canvas.
    func hold(_ flags: NSEvent.ModifierFlags) throws {
        canvas.flagsChanged(with: try require(NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: flags, timestamp: 1,
                                                               windowNumber: window.windowNumber, context: nil, characters: "",
                                                               charactersIgnoringModifiers: "", isARepeat: false, keyCode: 55)))
    }

    /// An arrow between two shapes of the board shown.
    @discardableResult
    func arrow(from: ShapeID, to: ShapeID) -> ShapeID {
        func bound(_ id: ShapeID) -> ArrowTerminal {
            .bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false))
        }
        return editor.add(Arrow(start: bound(from), end: bound(to)))
    }

    /// The shapes numbered, once `count` are.
    func numbered(_ count: Int) -> [[ShapeID]] {
        window.spin { self.editor.hops?.shown.count == count && self.editor.hops?.isAsking == false }
        return editor.hops?.shown.map(\.shapes) ?? []
    }
}

@MainActor let hopShippedTests = Suite("⌘ and a number, as shipped", [
    test("⌘ held: a note's arrows numbered both ways, 2 to the pill, ⌘↓ to its original on another board, what's joined to that numbered there, and ⌘[ twice back to the note") {
        let w = try NestedWindow()
        defer { w.board.close() }
        let (first, second) = w.nest.notes(on: 1), (original, other) = w.nest.notes(on: 2)
        let pill = w.pill(to: original, label: "Plans, first")
        w.arrow(from: second, to: pill)
        w.window.makeFirstResponder(w.canvas)
        w.editor.selection = second
        let keys = try w.goKeys()
        try w.hold(.command)
        expectEqual(w.numbered(2), [[first], [pill]], "one points to it, and it to the other")
        expect(keys.send(Chord("2", .command)).isKeyEquivalent)
        w.window.spin { w.editor.selectedShapeIDs == [pill] }
        expectEqual(w.editor.selectedShapeIDs, [pill], "the pill, there on the board")

        expect(keys.send(Chord(Key.down, .command)).isKeyEquivalent, "the canvas's key, before Go › Open Selection's")
        w.window.spin { w.editor.board == w.nest.sBoard }
        expectEqual(w.editor.board, w.nest.sBoard)
        expectEqual(w.editor.selectedShapeIDs, [original], "the real thing")
        expectEqual(w.editor.editingShapeID, nil)
        expectEqual(w.numbered(2), [[other], [second]], "its own arrow's, then the note joined to it from the board left")
        expectEqual(w.editor.hops?.shown.last?.isElsewhere, true)

        keys.send(Chord("[", .command))
        w.window.spin { w.editor.board == .root }
        expectEqual(w.editor.selectedShapeIDs, [pill], "back at the pill")
        keys.send(Chord("[", .command))
        w.window.spin { w.editor.selectedShapeIDs == [second] }
        expectEqual(w.editor.selectedShapeIDs, [second], "and the note")
        expectEqual(w.numbered(2), [[first], [pill]])
        try w.hold([])
        w.window.spin { w.editor.hops?.shown.isEmpty == true }
        expectEqual(w.editor.hops?.shown, [])
    },
    test("in a note being typed in ⌘ shows no number and ⌘1 is the text's; Return on a pill still types into it") {
        let w = try NestedWindow()
        defer { w.board.close() }
        let (first, _) = w.nest.notes(on: 1)
        w.window.makeFirstResponder(w.canvas)
        w.editor.selection = first
        let keys = try w.goKeys()
        expect(w.editor.beginEditing(first))
        w.window.spin { w.window.firstResponder is EditingTextView }
        try w.hold(.command)
        let shown = Date(timeIntervalSinceNow: 0.35)                // well after the numbers would be
        w.window.spin { Date() > shown }
        expectEqual(w.editor.hops?.shown, [])
        keys.send(Chord("1", .command))
        expectEqual(w.editor.editingShapeID, first)
        try w.hold([])
        w.editor.endEditing()
        let pill = w.pill(to: w.nest.notes(on: 2).0, label: "Plans, first")
        w.window.makeFirstResponder(w.canvas)
        w.editor.selection = pill
        keys.send(Chord(.return))
        expectEqual(w.editor.editingShapeID, pill)
    },
])
