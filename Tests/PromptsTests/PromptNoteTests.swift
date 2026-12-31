import AppKit
import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit
import TextEditing
import Titles

// A note in a prompt: its name between braces fills the row, and its words go where the blank was.

@MainActor private func row(_ h: EditorHarness, _ prompt: ShapeID, _ name: String) -> String? {
    h.editor.shapeParts(of: prompt).map(\.title).first { $0.hasPrefix(name + ":") }
}

@MainActor private func held(_ h: EditorHarness, _ prompt: ShapeID, _ name: String) -> [ShapeID]? {
    h.editor.document[prompt]?.typed(as: PromptCard.self)?.props.values(of: name).map(\.card)
}

@MainActor private func messages(_ h: EditorHarness, _ prompt: ShapeID) throws -> [String] {
    try require(h.editor.promptParts?.prompt?.request(of: prompt, at: nil)).runs.map(\.message)
}

/// Names a note as its pill does, and lets the typing rest.
@MainActor private func name(_ h: EditorHarness, _ notes: ShapeID..., as title: String) {
    h.editor.transact("Name") { tx in for note in notes { tx.update(note) { $0[TitleProperty.self] = title } } }
    h.wait(1000)
}

@MainActor let promptNoteTests = Suite("A note in a prompt", [
    test("typed out between braces, its row fills and shows its words, which go in the sentence with no title") {
        let h = try promptHarness(), note = h.memo("under five lines", "length", at: CGPoint(x: 600, y: 0)), prompt = h.prompt("", at: .zero)
        let typing = try Typing(h, prompt)
        typing.type("Keep it {{len}} and {{Length}}.")
        expectEqual(held(h, prompt, "len"), [])
        expectEqual(held(h, prompt, "Length"), [note], "capitals don't matter")
        h.editor.endEditing()
        expectEqual(row(h, prompt, "Length"), "Length: under five lines, from length, note")
        h.editor.transact { tx in _ = tx.put(note, called: "length", in: prompt, at: "len") }
        expectEqual(try messages(h, prompt), ["Keep it under five lines and under five lines."])
    },
    test("several lines run together in a sentence, and keep their lines on one of their own") {
        let h = try promptHarness(), note = h.memo("- short\n- plain", "tone", at: CGPoint(x: 600, y: 0))
        let inside = h.prompt("Be {{tone}} here", at: .zero), alone = h.prompt("Be:\n{{tone}}\nhere", at: CGPoint(x: 0, y: 300))
        for prompt in [inside, alone] { h.editor.transact("Fill") { _ = $0.put(note, called: "tone", in: prompt, at: "tone") } }
        expectEqual(try messages(h, inside), ["Be - short - plain here"])
        expectEqual(try messages(h, alone), ["Be:\n- short\n- plain\nhere"])
    },
    test("a note named on its board fills the rows that never held one, but none that was emptied, nor where two are as near") {
        let h = try promptHarness(), prompt = h.prompt("{{length}} {{tone}}", at: .zero)
        let length = h.memo("short", at: CGPoint(x: 600, y: 0)), one = h.memo("dry", at: CGPoint(x: 600, y: 200)), two = h.memo("warm", at: CGPoint(x: 600, y: 400))
        name(h, length, as: "length")
        expectEqual(held(h, prompt, "length"), [length])
        name(h, one, two, as: "tone")
        expectEqual(held(h, prompt, "tone"), [], "nothing is guessed")
        h.editor.transact("Remove Card") { $0.update(prompt, as: PromptCard.self) { $0.props.blanks[0].values = [] } }
        name(h, length, as: "other")
        name(h, length, as: "length")
        expectEqual(held(h, prompt, "length"), [], "emptied, it stays empty")
    },
    test("{{ lists the notes by name and first words, and the one picked of two as near fills the row") {
        let h = try promptHarness(), one = h.memo("dry", "tone", at: CGPoint(x: 600, y: 0)), two = h.memo("warm", "tone", at: CGPoint(x: 600, y: 200))
        let prompt = h.prompt("", at: .zero), typing = try Typing(h, prompt)
        typing.type("Be {{to")
        typing.press("\u{F701}", 125)
        typing.press("\r", 36)
        expectEqual(h.editor.document[prompt]?.typed(as: PromptCard.self)?.props.text.plainText(), "Be {{tone}}")
        expectEqual(held(h, prompt, "tone"), [two])
        typing.type(" or {{Tone}}")
        expectEqual(held(h, prompt, "Tone"), [], "typed whole, two as near fill nothing")
        typing.press("\r", 36)
        expectEqual(held(h, prompt, "Tone"), [one], "and the list stays open with both")
    },
    test("the names are the file's as the list opened, so a letter costs the names and never the file; opened again they're read again") {
        let h = try promptHarness()
        h.memo("dry", "tone", at: CGPoint(x: 600, y: 0))
        let prompt = h.prompt("", at: .zero), typing = try Typing(h, prompt)
        typing.type("Be {{t")
        let late = h.memo("four", "tons", at: CGPoint(x: 600, y: 200))
        typing.type("on")
        typing.press("\u{F701}", 125)
        typing.press("\r", 36)
        expectEqual(h.editor.document[prompt]?.typed(as: PromptCard.self)?.props.text.plainText(), "Be {{tone}}", "the only one there is to pick")
        typing.type(" {{ton")
        typing.press("\u{F701}", 125)
        typing.press("\r", 36)
        expectEqual(held(h, prompt, "tons"), [late])
    },
    test("let go on the words it goes in by its name with its row filled, and another on the row runs it once with each") {
        let h = try promptHarness(), length = h.memo("under five lines", "length", at: CGPoint(x: 600, y: 300)), longer = h.memo("as long as it needs", "longer", at: CGPoint(x: 600, y: 500))
        let prompt = h.prompt("Keep it", at: .zero)
        h.press(at: CGPoint(x: 610, y: 310))
        h.drag(to: CGPoint(x: 340, y: 20))
        h.release()
        expectEqual(h.editor.document[prompt]?.typed(as: PromptCard.self)?.props.text.plainText(), "Keep it {{length}}")
        expectEqual(held(h, prompt, "length"), [length])
        expectEqual(h.editor.document[length]?.box?.origin, CGPoint(x: 600, y: 300), "and it goes back")
        let part = try require(h.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("length:") })
        h.press(at: CGPoint(x: 610, y: 510))
        h.drag(to: CGPoint(x: part.rect.midX, y: part.rect.midY))
        h.release()
        expectEqual(held(h, prompt, "length"), [length, longer])
        expectEqual(row(h, prompt, "length"), "length: 2 notes")
        expectEqual(try messages(h, prompt), ["Keep it under five lines", "Keep it as long as it needs"])
    },
    test("let go on its words a note does what it does on a page: used at the caret between words, filling a blank, or in another's place, and the pointer says which") {
        let h = try promptHarness(), one = h.memo("dry", "tone", at: CGPoint(x: 600, y: 300)), two = h.memo("warm", "warmth", at: CGPoint(x: 600, y: 600))
        let plain = h.memo("under five lines", at: CGPoint(x: 600, y: 900)), prompt = h.prompt("Say {{change}}. Keep it short", at: .zero)
        @MainActor func aim() -> NoteAimInWords? { PromptInWords(prompt, in: h.editor)?.aim }
        @MainActor func text() -> String? { h.editor.document[prompt]?.typed(as: PromptCard.self)?.props.text.plainText() }
        /// The middle of some of the words, as they're drawn.
        @MainActor func middle(of words: String) throws -> CGPoint {
            let placed = try require(h.editor.registry.mentionTextPlacements(of: try require(h.editor.document[prompt]), in: h.editor.shapeContext).last)
            let string = placed.style.measuredString(placed.text, width: placed.box.width, names: placed.names), range = (string.string as NSString).range(of: words)
            let box = try require(placed.style.lineRects(of: [range], in: string, size: placed.box.size)[0].first, "\(words) in \(string.string)")
            return CGPoint(x: placed.box.minX + box.midX, y: placed.box.minY + box.midY)
        }
        @MainActor func carry(_ note: ShapeID, over words: String) throws {
            let from = try require(h.editor.document[note]?.box?.origin)
            h.press(at: CGPoint(x: from.x + 10, y: from.y + 10))
            h.drag(to: try middle(of: words))
        }
        // Between words, never inside one: the caret stands where it goes in.
        try carry(one, over: "Keep")
        expectEqual(aim()?.said, "Use tone here")
        expectEqual(aim()?.marks, 1)
        expectEqual(aim()?.isTaking, false)
        expectEqual(h.editor.hintedShapeID, prompt)
        h.release()
        expect(["Say {{change}}. {{tone}} Keep it short", "Say {{change}}. Keep {{tone}} it short"].contains(text()), "\(text() ?? "")")
        expectEqual(held(h, prompt, "tone"), [one])
        expectEqual(h.editor.undoHistory.undoName, "Use Note")
        h.editor.undo()
        // On the blank it fills it, and one with no title takes its name.
        try carry(plain, over: "{{change}}")
        expectEqual(aim()?.said, "Fill change")
        expectEqual(aim()?.isTaking, true)
        h.release()
        expectEqual(text(), "Say {{change}}. Keep it short")
        expectEqual(held(h, prompt, "change"), [plain])
        expectEqual(h.editor.document[plain]?[TitleProperty.self], "change")
        // And on one that's filled it takes the place of what's there.
        try carry(two, over: "{{change}}")
        expectEqual(aim()?.said, "Swap change for warmth")
        h.release()
        expectEqual(held(h, prompt, "change"), [two])
        expectEqual(h.editor.undoHistory.undoName, "Swap Note")
        try carry(two, over: "{{change}}")
        expectEqual(aim()?.said, nil, "it's there already")
        h.release()
        expectEqual(held(h, prompt, "change"), [two])
        // A full stop follows what's put before it with no space.
        try carry(one, over: "short")
        h.drag(to: CGPoint(x: 340, y: try middle(of: "short").y))
        h.release()
        expectEqual(text(), "Say {{change}}. Keep it short {{tone}}")
        // Off the words the first empty row is lit, which says it for itself.
        h.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.blanks = [] } }
        let foot = try require(h.editor.shapeContext.frame(of: prompt)).maxY - 6
        h.press(at: CGPoint(x: 610, y: 310))
        h.drag(to: CGPoint(x: 100, y: foot))
        expect(h.editor.hintedPart != nil && aim() == nil)
        h.release()
        expectEqual(held(h, prompt, "change"), [one])
    },
    test("a note let go on a card named in the words takes its place, and several at once are used together") {
        let h = try promptHarness(), one = h.memo("dry", "tone", at: CGPoint(x: 600, y: 300)), two = h.memo("warm", "warmth", at: CGPoint(x: 600, y: 600))
        let prompt = h.prompt(MentionText([.text("Say "), .mention(one, label: "tone"), .text(". Then stop")]), at: .zero)
        @MainActor func aim() -> NoteAimInWords? { PromptInWords(prompt, in: h.editor)?.aim }
        let placed = try require(h.editor.registry.mentionTextPlacements(of: try require(h.editor.document[prompt]), in: h.editor.shapeContext).last)
        let string = placed.style.measuredString(placed.text, width: placed.box.width, names: placed.names)
        let pill = try require(placed.style.lineRects(of: [NSRange(location: 4, length: 1)], in: string, size: placed.box.size)[0].first)
        h.press(at: CGPoint(x: 610, y: 610))
        h.drag(to: CGPoint(x: placed.box.minX + pill.midX, y: placed.box.minY + pill.midY))
        expectEqual(aim()?.said, "Swap tone for warmth")
        h.release()
        expectEqual(h.editor.document[prompt]?.typed(as: PromptCard.self)?.props.text, "Say {{warmth}}. Then stop")
        expectEqual(held(h, prompt, "warmth"), [two])
        h.editor.selectedShapeIDs = [one, two]
        h.press(at: CGPoint(x: 610, y: 610))
        h.drag(to: CGPoint(x: 340, y: placed.box.minY + 9))
        expectEqual(aim()?.said, "Use 2 notes here")
        h.release()
        expectEqual(h.editor.document[prompt]?.typed(as: PromptCard.self)?.props.text, "Say {{warmth}}. Then stop {{tone}}, {{warmth}}")
    },
    test("a frame of notes in a row runs it once with each, and a note added to it once more") {
        let h = try promptHarness(), corral = ShapeRecord(Corral(CGRect(x: 900, y: 0, width: 600, height: 400)))
        h.editor.transact { $0.insert(corral) }
        let one = h.memo("short", at: CGPoint(x: 920, y: 20)), two = h.memo("long", at: CGPoint(x: 920, y: 200))
        h.editor.put([one, two], in: corral.id)
        let prompt = h.prompt("Be {{a}}", at: .zero)
        h.editor.transact("Fill") { _ = $0.put(corral.id, called: "lengths", in: prompt, at: "a") }
        expectEqual(row(h, prompt, "a"), "a: 2 notes")
        expectEqual(try messages(h, prompt), ["Be short", "Be long"])
        let three = h.memo("middling", at: CGPoint(x: 1140, y: 20))
        h.editor.put([three], in: corral.id)
        expectEqual(row(h, prompt, "a"), "a: 3 notes")
    },
    test("a reference in a row counts as its note: its words show and are sent") {
        let h = try promptHarness(), note = h.memo("short", "length", at: CGPoint(x: 600, y: 0)), pill = h.tag(note)
        let prompt = h.prompt("Be {{a}}", at: .zero)
        h.editor.transact("Fill") { _ = $0.put(pill, called: "length", in: prompt, at: "a") }
        expectEqual(row(h, prompt, "a"), "a: short, from length, note")
        expectEqual(try messages(h, prompt), ["Be short"])
    },
    test("a changed note marks the answers that were sent its words") {
        let desk = try Desk(), note = desk.h.memo("short", "length", at: CGPoint(x: 600, y: 0)), prompt = desk.h.prompt("Be {{length}}", at: .zero)
        desk.h.editor.transact("Fill") { _ = $0.put(note, called: "length", in: prompt, at: "length") }
        desk.answer(prompt, "Done")
        expectEqual(desk.words(prompt).turns.last?.you, "Be short", "the turn says the words")
        expect(!desk.says(prompt).contains { $0.contains("from before your change") }, "\(desk.says(prompt))")
        desk.h.editor.transact { $0.update(note, as: Memo.self) { $0.props.text = "long" } }
        desk.h.wait(400)
        expect(desk.says(prompt).contains { $0.contains("from before your change") }, "\(desk.says(prompt))")
    },
    test("typed in the reply, and in a turn opened to be asked again, a name fills that one's row") {
        let desk = try Desk(), note = desk.h.memo("short", "length", at: CGPoint(x: 600, y: 0)), prompt = desk.h.prompt("", at: .zero)
        desk.answer(prompt, to: "Write it", "Done")
        desk.model.queue("Shorter now")
        let reply = try Typing(desk.h, prompt)
        reply.type("Make it {{length}}")
        reply.text.onCommit?()
        desk.until { desk.latest(prompt) == "Shorter now" }
        expectEqual(desk.model.lastRequest?.messages.last?.text, "Make it short")
        expectEqual(desk.words(prompt).turns.last?.you, "Make it short")
        try desk.press("You: Write it", on: prompt)
        let turn = try Typing(desk.h, prompt)
        turn.type(" {{length}}")
        desk.model.queue("Anew")
        turn.text.onCommit?()
        desk.until { desk.latest(prompt) == "Anew" }
        expectEqual(desk.model.lastRequest?.messages.map(\.text), ["Write it short"])
        expectEqual(desk.card(prompt).turns.last?.blanks.first?.values.map(\.card), [note])
    },
    test("a note with a title and nothing under it has no words, and nothing is sent") {
        let h = try promptHarness(), note = h.memo("", "length", at: CGPoint(x: 600, y: 0)), prompt = h.prompt("Be {{length}}", at: .zero)
        h.editor.transact("Fill") { _ = $0.put(note, called: "length", in: prompt, at: "length") }
        expectEqual(row(h, prompt, "length"), "length: length · no words")
        expectEqual(try require(h.editor.promptParts?.prompt?.request(of: prompt, at: nil)).obstacles, [.notText(blank: "length", label: "length")])
    },
])
