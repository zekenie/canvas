import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import Geometry
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit

/// `Run` with the real front of the card (`Prompt`), by keys and clicks alone.
@MainActor let runMergedTests = Suite("Running from the card", [
    test("⌘⏎ runs it, a press on the answer selects its words, O turns it, and ⌘. stops it") {
        let model = ScriptedLanguageModel(), h = try EditorHarness(plugins: Desk.plugins(model))
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        h.editor.turn(PromptKit.self, on: true)
        let memo = h.memo("A", at: CGPoint(x: 600, y: 0)), prompt = h.prompt("Say {{it}}", at: CGPoint(x: 40, y: 40)), board = try require(h.editor.promptBoard)
        h.editor.transact { tx in tx.put(memo, called: "A", in: prompt, at: "it") }
        @MainActor func command(_ key: String) -> Bool {
            h.hold(.command)
            defer { h.hold([]) }
            return h.key(key)
        }
        @MainActor func pressWords() throws {
            h.wait(700)
            let answer = try require(h.editor.shapeParts(of: prompt).last { $0.title.hasPrefix("Claude: ") })
            h.click(at: CGPoint(x: answer.rect.minX + 25, y: answer.rect.minY + 12), clickCount: 2)
            expectEqual(h.editor.editingShapeID, prompt)
        }
        h.editor.selection = prompt
        model.queue("Keep the zoom")
        expect(command("\r"))
        spinRunLoop(until: { board.standing(of: prompt) == .finished }, timeout: 5)
        h.wait(60)
        try pressWords()
        let words = try require(h.editor.makeEditingView()?.firstResponder as? NSTextView)
        expectEqual((words.string as NSString).substring(with: words.selectedRange()), "Keep")
        words.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        expectEqual(h.editor.editingShapeID, nil)
        for turned in [true, false] {
            expect(h.key("o"))
            h.wait(400)
            expectEqual(board.look(of: prompt).isTurned, turned)
        }
        model.queue(script: [.hold])
        expect(command("\r"))
        spinRunLoop(until: { model.waiting == 1 }, timeout: 5)
        h.wait(60)
        h.editor.selection = prompt
        expect(command("."))
        spinRunLoop(until: { board.standing(of: prompt) == .stopped }, timeout: 5)
    },
])
