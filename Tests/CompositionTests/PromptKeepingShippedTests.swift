import AppKit
import CanvasTesting
@_spi(Host) import Canvas
import CanvasUI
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

/// A board document with a prompt that has its answer, and the answer open and typed in, in a window.
@MainActor
private func typingInAnAnswer(_ words: String, _ typed: String) throws -> (board: BoardDocument, prompt: ShapeID, text: NSTextView, window: NSWindow) {
    try configureBoards(model: ScriptedLanguageModel(answers: [words]))
    let board = BoardDocument(), editor = board.editor
    editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
    editor.turn(PromptKit.self, on: true)
    let card = ShapeRecord(PromptCard(frame: CGRect(x: 40, y: 80, width: 360, height: 100), text: MentionText([.text("Say it")])))
    editor.transact { $0.insert(card) }
    try require(editor.promptParts?.runs).run([card.id])
    expect(spinRunLoop(until: { editor.file.latestAnswer(of: card.id)?.text == words && editor.promptBoard?.runs(of: card.id) == nil }, timeout: 20))
    editor.undoHistory.seal()
    let part = try require(editor.shapeParts(of: card.id).first { $0.title.hasPrefix("Claude: ") })
    expect(editor.beginEditing(card.id, at: CGPoint(x: part.rect.minX + 30, y: part.rect.minY + 8)))
    let made = try require(editor.makeEditingView()), text = try require(made.firstResponder as? NSTextView)
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 800), styleMask: [.borderless], backing: .buffered, defer: true)
    window.contentView?.addSubview(made.view)
    made.view.frame = editor.camera.toView(try require(editor.editingFrame))
    window.makeFirstResponder(text)
    text.selectAll(nil)
    text.insertText(typed, replacementRange: NSRange(location: NSNotFound, length: 0))
    return (board, card.id, text, window)
}

/// The rows of a picture's pixels where the first line of a prompt's answer stands, one channel of each (its alpha is first).
@MainActor private func answerLine(of data: Data, _ prompt: ShapeID) throws -> (words: [[Int]], size: CGSize) {
    let registry = try ShippedPlugins.registry(pasteboard: NSPasteboard.withUniqueName(), model: ScriptedLanguageModel())
    let picture = try BoardPicture(data: data, registry: registry)
    let size = picture.size(within: CGSize(width: 1600, height: 1200))
    let rep = try require(picture.image(size: size, scale: 1, appearance: NSAppearance(named: .aqua)!).map(NSBitmapImageRep.init))
    let editor = CanvasEditor(registry: registry)
    editor.replaceFile(with: try BoardCodec(registry: registry).decode(data).file)
    let card = try require(editor.shapeContext.frame(of: prompt))
    let claude = try require(editor.shapeParts(of: prompt).first { $0.title.hasPrefix("Claude: ") }).rect
    // The picture is the board's one card and a margin round it.
    let origin = CGPoint(x: (size.width - card.width) / 2, y: (size.height - card.height) / 2)
    let top = Int(claude.minY - card.minY + origin.y), left = Int(claude.minX - card.minX + origin.x)
    return ((top..<top + 30).map { y in (left..<left + 300).map { x in pixel(rep, at: CGPoint(x: x, y: y))[1] } }, size)
}

@MainActor let promptKeepingShippedTests = Suite("Keeping a prompt's answer, on a shipped board", [
    test("an answer being typed in is in the file as it's saved then, and there once the board that was closed on it is opened again") {
        for (typed, says) in [("Hold the zoom", "Hold the zoom"), ("", "Keep the zoom")] {
            let (board, prompt, _, window) = try typingInAnAnswer("Keep the zoom", typed)
            expectEqual(board.editor.editingShapeID, prompt)
            let data = try board.data(ofType: boardType)
            board.close()
            let again = BoardDocument()
            defer { again.close() }
            try again.read(from: data, ofType: boardType)
            expectEqual(again.editor.file.latestAnswer(of: prompt)?.text, says, "“\(typed)”")
            expect(again.loadReport.isEmpty)
            let titles = again.editor.shapeParts(of: prompt).map(\.title)
            expect(titles.contains(typed.isEmpty ? "Claude: \(says)" : "Claude: \(says), edited"), "\(titles)")
            withExtendedLifetime(window) {}
        }
    },
    test("Quick Look's picture of a board has an edited answer's words, as one that came so") {
        @MainActor func saved(_ words: String, _ typed: String?) throws -> (Data, ShapeID) {
            let (board, prompt, text, window) = try typingInAnAnswer(words, typed ?? words)
            defer { board.close() }
            board.editor.endEditing()
            withExtendedLifetime((text, window)) {}
            return (try board.data(ofType: boardType), prompt)
        }
        let edited = try saved("Keep the zoom", "Hold my pan"), came = try saved("Hold my pan", nil), was = try saved("Keep the zoom", nil)
        let pictures = try [edited, came, was].map { try answerLine(of: $0.0, $0.1) }
        expect(pictures[0].words.joined().contains { $0 < 120 }, "ink where the words are")
        expect(pictures[0].words == pictures[1].words, "the words that were typed")
        expect(pictures[0].words != pictures[2].words, "not those that came")
    },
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
