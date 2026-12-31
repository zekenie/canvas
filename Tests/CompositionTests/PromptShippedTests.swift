import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Clipboard
import LanguageModels
import Mentions
import Prompts
import Selection
import ShippedTesting
import StickyNotes
import TestKit

// A prompt as shipped, copied: what a kit's own tests, with no clipboard, can't hold.

@MainActor private func rows(_ editor: CanvasEditor, _ prompt: ShapeID) -> [String] { editor.shapeParts(of: prompt).map(\.title).filter { $0.hasPrefix("a:") } }

@MainActor let promptShippedTests = Suite("Shipped prompts", [
    test("a copy has its cards, copied with it or not; in another file, the one not copied is gone") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        @MainActor func board() -> CanvasEditor { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel()) }
        let editor = board(), note = editor.add(StickyNote(frame: CGRect(x: 0, y: 0, width: 200, height: 200), text: "Ann"))
        let prompt = editor.add(PromptCard(frame: CGRect(x: 400, y: 0, width: 360, height: 46), text: "{{a}}"))
        editor.transact("Fill") { _ = $0.put(note, called: "Ann", in: prompt, at: "a") }
        expectEqual(rows(editor, prompt), ["a: Ann, from Ann, note"], "a note says its words, and its name")
        expectEqual(rows(editor, try require(editor.duplicate([prompt]).first)), ["a: Ann, from Ann, note"])
        let both = editor.duplicate([note, prompt]), copy = try require(both.first { editor.document[$0]?.kind == PromptCard.kind })
        editor.transact("Delete") { $0.delete([note]) }
        expectEqual(rows(editor, copy), ["a: Ann, from Ann, note"], "the copy of the card, not the card")
        expectEqual(rows(editor, prompt), ["a: Ann · gone"])
        editor.selectedShapeIDs = [copy]
        editor.perform(.copy)
        let other = board()
        other.perform(.paste)
        expectEqual(rows(other, try require(other.document.shapes.first?.id)), ["a: Ann · gone"])
    },
])
