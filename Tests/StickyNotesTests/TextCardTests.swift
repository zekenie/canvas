import Canvas
import CanvasTesting
import CoreGraphics
import Mentions
import StickyNotes
import TestKit

// A note as a text card (`registrar.textCard`): read, made and added to as words, by what names no notes.

@MainActor let noteTextCardTests = Suite("A note as a text card", [
    test("a note is its words, and words become a new note in the rectangle, grown to hold them") {
        let h = try EditorHarness(plugins: notePlugins)
        let registry = h.editor.registry
        expectEqual(registry.newTextCardKind, StickyNote.kind)
        let frame = CGRect(x: 40, y: 60, width: 260, height: 100)
        let words = MentionText(stored: "Ship it, @[Ada](shape:6F1C2E8A-4B57-4C55-9C43-0D6B7E3B9A11)")
        let made = try require(registry.newTextCard(words, in: frame))
        expectEqual(made.box, frame)
        expectEqual(registry.words(of: made), words)
        expectEqual(made.typed(as: StickyNote.self)?.props.givenHeight, 100)
        let long = MentionText(plain: Array(repeating: "a line", count: 20).joined(separator: "\n"))
        let tall = try require(registry.newTextCard(long, in: frame))
        expect((tall.box?.height ?? 0) > 100, "grown past the rectangle for its words")
        expectEqual(tall.box?.origin, frame.origin)
        expect(registry.words(of: AnyShapeRecord(ShapeRecord(StickyNote()))) == MentionText(plain: ""))
    },
    test("words added at a note's end go on a line of their own, the note as tall as they need") {
        let h = try EditorHarness(plugins: notePlugins)
        let id = h.add(StickyNote(frame: CGRect(x: 0, y: 0, width: 260, height: 200), text: "First"))
        let more = MentionText(plain: Array(repeating: "more", count: 30).joined(separator: "\n"))
        h.editor.transact("Keep") { transaction in
            transaction.update(id) { _ = h.editor.registry.append(more, to: &$0) }
        }
        let note = try require(h.editor.document[id]?.typed(as: StickyNote.self))
        expectEqual(note.props.text.plainText(), "First\n" + more.plainText())
        expect(note.props.frame.height > 200)
        expectEqual(h.editor.undoHistory.undoName, "Keep")
    },
])
