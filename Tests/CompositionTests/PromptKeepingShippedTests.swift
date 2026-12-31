import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import Foundation
import Geometry
import LanguageModels
import Mentions
import Prompts
import Selection
import ShippedTesting
import StickyNotes
import TestKit

/// A board of the shipped plugins with the kit on and a prompt that has its answer.
@MainActor
private func answered(_ text: String) throws -> (h: EditorHarness, prompt: ShapeID) {
    let model = ScriptedLanguageModel(answers: [text])
    let h = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, model: model) }
    h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
    h.editor.turn(PromptKit.self, on: true)
    let card = ShapeRecord(PromptCard(frame: CGRect(x: 40, y: 80, width: 360, height: 100), text: MentionText([.text("Say it")])))
    h.editor.transact { $0.insert(card) }
    h.editor.undoHistory.seal()
    try require(h.editor.promptParts?.runs).run([card.id])
    expect(spinRunLoop(until: { h.editor.file.latestAnswer(of: card.id)?.text == text }, timeout: 20))
    h.wait(400)
    h.editor.undoHistory.seal()
    return (h, card.id)
}

/// The middle of the dot beside a prompt's last answer, where a drag of it starts.
@MainActor func answerDot(_ editor: CanvasEditor, _ prompt: ShapeID) throws -> CGPoint {
    let frame = try require(editor.shapeContext.frame(of: prompt))
    let answer = try require(editor.shapeParts(of: prompt).last { $0.title.hasPrefix("Claude: ") }, "\(editor.shapeParts(of: prompt).map(\.title))")
    return CGPoint(x: frame.maxX + 12 / editor.camera.zoom, y: answer.rect.midY)
}

@MainActor let promptKeepingShippedTests = Suite("Keeping a prompt's answer, on a shipped board", [
    test("Keep as Note puts a new note of the answer beside the prompt, an arrow from it, in one step; Copy Answer copies it") {
        let (h, prompt) = try answered("Keep the zoom when a board reopens")
        let before = h.editor.document
        h.editor.selection = prompt
        // Over the turn it's all a turn can do, whatever else the shipped plugins have for a card; off it, the card's.
        expectEqual(try require(h.secondaryClick(at: CGPoint(x: 60, y: 100))).outline,
                    ["Run Again", "Edit", "Continue on New Card", "—", "Keep as Note", "Keep Thread as Note", "Copy Answer", "—", "Delete from Here"])
        let frame = try require(h.editor.shapeContext.frame(of: prompt))
        let menu = try require(h.secondaryClick(at: CGPoint(x: frame.midX, y: frame.maxY - 5)))
        for item in ["Turn Over", "Keep as Note", "Keep Thread as Note", "Copy Answer", "Cut", "Delete"] { expect(menu.outline.contains(item), "\(menu.outline)") }
        expect(h.editor.perform(.keepAsNote, on: [prompt]))
        let note = try require(h.editor.document.shapes.first { $0.typed(as: StickyNote.self) != nil })
        expectEqual(note.typed(as: StickyNote.self)?.props.text.plainText(), "Keep the zoom when a board reopens")
        let arrow = try require(h.editor.document.shapes.first { h.editor.registry.connectionEnds(of: $0) != nil })
        expectEqual(h.editor.registry.connectionEnds(of: arrow).map { [$0.from, $0.to] }, [prompt, note.id])
        expectEqual(arrow[ChannelProperty.self], nil, "it only says where the words came from")
        h.editor.undo()
        expectEqual(h.editor.document, before)
        expect(h.editor.perform(.copyAnswer, on: [prompt]))
        expectEqual(ShippedPlugins.pasteboard.string(forType: .string), "Keep the zoom when a board reopens")
    },
    test("Keep Thread as Note keeps every turn, yours quoted, a pill still a pill; ⌥ held has no say where an answer is kept by name") {
        let (h, prompt) = try answered("Update zoom persistence logic")
        let card = ShapeRecord(StickyNote(frame: CGRect(x: 640, y: 560, width: 200, height: 200), text: "the zoom"))
        h.editor.transact { $0.insert(card) }
        let pill = MentionText([.text("say more\nabout "), .mention(PartAddress(card.id), label: "the zoom")])
        let first = try require(h.editor.document[prompt]?.typed(as: PromptCard.self)?.props.turns.first)
        h.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.turns.append(PromptTurn(id: PartID(), text: pill, blanks: first.blanks)) } }
        h.editor.undoHistory.seal()
        let thread = "> Say it\n\nUpdate zoom persistence logic\n\n> say more\n> about @the zoom"
        let before = h.editor.document
        @MainActor func made() -> [ShapeRecord<StickyNote>] { h.editor.document.shapes.filter { before[$0.id] == nil }.compactMap { $0.typed(as: StickyNote.self) } }

        expect(h.editor.perform(.keepThreadAsNote, on: [prompt]))
        let note = try require(made().first)
        expectEqual(note.props.text.plainText(), thread)
        expectEqual(note.props.text.mentioned, [card.id])
        expectEqual(h.editor.undoHistory.undoName, "Keep Thread as Note")
        h.editor.undo()
        expectEqual(h.editor.document, before)

        h.hold(.option)
        expect(h.editor.perform(.keepAsNote, on: [prompt]))
        h.hold([])
        expectEqual(made().map { $0.props.text.plainText() }, ["Update zoom persistence logic"])
        h.editor.undo()
    },
    test("its dot dragged with ⌥ held says Keep thread as note, and makes a note of the thread where it's let go") {
        let (h, prompt) = try answered("the answer")
        h.editor.selection = prompt
        let runner = try require(h.editor.service(PromptRunner.self))
        let before = h.editor.document
        h.move(to: try answerDot(h.editor, prompt))
        h.press()
        h.drag(to: CGPoint(x: 700, y: 200), speed: 2)
        expectEqual(runner.dragSays, "Keep as note")
        h.hold(.option)
        expectEqual(runner.dragSays, "Keep thread as note")
        h.release()
        h.hold([])
        h.wait(400)
        let notes = h.editor.document.shapes.filter { before[$0.id] == nil }.compactMap { $0.typed(as: StickyNote.self) }
        expectEqual(notes.map { $0.props.text.plainText() }, ["> Say it\n\nthe answer"])
        expectEqual(h.editor.undoHistory.undoName, "Keep Thread as Note")
    },
    test("a long answer's note is as tall as its words") {
        let (h, prompt) = try answered((1...60).map { "Line \($0) of a long answer" }.joined(separator: "\n"))
        expect(h.editor.perform(.keepAsNote, on: [prompt]))
        let note = try require(h.editor.document.shapes.first { $0.typed(as: StickyNote.self) != nil })
        expect(try require(h.editor.shapeContext.frame(of: note.id)).height > 60 * 15, "\(String(describing: h.editor.shapeContext.frame(of: note.id)))")
    },
    test("its dot dragged to the board says Keep as note, and makes one where it's let go; onto a note it says and does Add to note") {
        let (h, prompt) = try answered("the answer")
        let note = ShapeRecord(StickyNote(frame: CGRect(x: 640, y: 560, width: 200, height: 200), text: "mine"))
        h.editor.transact { $0.insert(note) }
        h.editor.undoHistory.seal()
        h.editor.selection = prompt
        let dot = try answerDot(h.editor, prompt)
        let runner = try require(h.editor.service(PromptRunner.self))
        h.move(to: dot)
        h.press()
        h.drag(to: CGPoint(x: 560, y: 320), speed: 2)
        expectEqual(runner.dragSays, "Keep as note")
        h.drag(to: try require(h.editor.shapeContext.frame(of: note.id)).center, speed: 2)
        expectEqual(runner.dragSays, "Add to note")
        h.release()
        h.wait(400)
        expectEqual(h.editor.document[note.id]?.typed(as: StickyNote.self)?.props.text.plainText(), "mine\n\nthe answer")
        expectEqual(runner.dragSays, nil)
        let notes = h.editor.document.shapes.count { $0.typed(as: StickyNote.self) != nil }
        h.move(to: dot)
        h.press()
        h.drag(to: CGPoint(x: 700, y: 200), speed: 2)
        h.release()
        h.wait(400)
        expectEqual(h.editor.document.shapes.count { $0.typed(as: StickyNote.self) != nil }, notes + 1)
    },
])
