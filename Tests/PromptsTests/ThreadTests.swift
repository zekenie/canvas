import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import Find
import Foundation
import Geometry
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit
import TextEditing
import Titles

/// A prompt on a skill of two files, asked and answered once, the second file read for it.
@MainActor private struct Talk {
    let desk: Desk, prompt: ShapeID, skill: ShapeID, main: ShapeID, examples: ShapeID
    var editor: CanvasEditor { desk.editor }

    init(pasteboard: NSPasteboard? = nil) throws {
        desk = try Desk(pasteboard: pasteboard)
        (skill, main) = desk.h.skill(saying: "Say why.\n")
        examples = desk.h.file("examples.md", "One", in: skill, at: CGPoint(x: 24, y: 200))
        prompt = desk.h.prompt("Write it", at: CGPoint(x: 700, y: 0))
        desk.join(prompt, to: skill)
        editor.undoHistory.seal()
        desk.run(prompt, [.read("examples.md"), .text("First"), .end(.endTurn)])
        editor.undoHistory.seal()
    }

    /// The part of one half of a turn, by its place.
    func half(_ who: String, _ index: Int = 0) throws -> ShapePart {
        let halves = editor.shapeParts(of: prompt).filter { $0.title.hasPrefix("\(who): ") }
        return try require(halves.indices.contains(index) ? halves[index] : nil, "\(desk.buttons(prompt))")
    }

    /// Puts the keys on one half of a turn.
    func onto(_ who: String, _ index: Int = 0) throws {
        editor.selection = prompt
        expect(editor.focusPart(try half(who, index).id, of: prompt))
    }

    func tall() throws -> CGFloat { try require(editor.shapeContext.frame(of: prompt)).height }
}

@MainActor let threadTests = Suite("A prompt's thread", [
    test("a reply goes with what was said before it, each file read then sent as it is now, the skill as it is now and said once") {
        let talk = try Talk(), desk = talk.desk
        desk.h.write(talk.examples, "Two")
        desk.write("Shorter", on: talk.prompt)
        expectEqual(desk.button(talk.prompt), "Reply")
        desk.run(talk.prompt, [.text("Second"), .end(.endTurn)])
        let asked = try require(desk.model.lastRequest)
        expectEqual(asked.system, "Say why.\n")
        expectEqual(asked.messages.map(\.text), ["Write it", "First", "Shorter"])
        expectEqual(asked.messages.map(\.role), [.user, .assistant, .user])
        expectEqual(asked.messages[0].reads, [ModelFiles.File("examples.md", text: "Two")])
        expectEqual(desk.words(talk.prompt).turns.map(\.you), ["Write it", "Shorter"])
        expectEqual(desk.words(talk.prompt).turns.map(\.claude),
                    [["loaded commit-message 3", "read examples.md 1", "First", "from before your change", "changed examples.md, 1 added, 1 removed"], ["Second", "finished 0.0 s"]],
                    "what's loaded isn't loaded again")
        // Written since, what's changed is said after the turn it came after, not by loading it anew.
        desk.h.write(talk.main, "Say why, briefly.\n")
        desk.write("Again", on: talk.prompt)
        desk.run(talk.prompt, [.text("Third"), .end(.endTurn)])
        expectEqual(desk.says(talk.prompt), ["Third", "finished 0.0 s"])
        expectEqual(desk.words(talk.prompt).turns.map { Array($0.claude.suffix(2)) }[1], ["from before your change", "changed SKILL.md, 1 added, 1 removed"])
    },
    test("a stopped answer goes on in the talk as it was left, and one that never came leaves none") {
        let talk = try Talk(), desk = talk.desk
        desk.write("More", on: talk.prompt)
        desk.model.queue(script: [.hold])
        desk.run(talk.prompt)
        desk.until { desk.model.waiting == 1 }
        desk.end([talk.prompt])
        desk.write("Go on", on: talk.prompt)
        desk.run(talk.prompt, [.text("Third"), .end(.endTurn)])
        let messages = try require(desk.model.lastRequest).messages
        expectEqual(messages.first?.text, "Write it")
        expectEqual(messages.last?.text.hasSuffix("Go on"), true, "\(messages)")
        expectEqual(messages.map(\.role), [.user, .assistant, .user, .user])
        expect(messages.allSatisfy { !$0.text.isEmpty }, "\(messages)")
    },
    test("the one button is Run, Reply, Run Again or Retry by what's written and how the last turn ended, and its count is what it would send") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt
        expectEqual(desk.button(prompt), "Run Again")
        let again = try require(desk.count(prompt))
        desk.write("Shorter, and say what someone sees", on: prompt)
        expectEqual(desk.button(prompt), "Reply")
        let reply = try require(desk.count(prompt))
        expect(reply != again, "\(reply), \(again)")
        desk.write("", on: prompt)
        expectEqual([desk.button(prompt), desk.count(prompt)], ["Run Again", again])
        desk.run(prompt, [.fail(.overloaded)])
        expectEqual(desk.button(prompt), "Retry")
        expectEqual(desk.card(prompt).turns.count, 1, "asked again, not said again")
        desk.run(prompt, [.text("At last"), .end(.endTurn)])
        expectEqual(desk.says(prompt).suffix(2), ["At last", "finished 0.0 s"])
        expectEqual(desk.card(prompt).turns.count, 1)
    },
    test("⌘Z after a reply puts its words back in the box, its answer with it on ⇧⌘Z; a run whose turn goes is stopped, with what came") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt
        desk.write("Shorter", on: prompt)
        talk.editor.undoHistory.seal()
        desk.model.queue(script: [.text("Half"), .hold, .text(" and whole"), .end(.endTurn)])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        talk.editor.undo()
        expectEqual([desk.turns(prompt), [desk.card(prompt).text.plainText()]], [["Write it"], ["Shorter"]])
        desk.until { desk.model.waiting == 0 }
        desk.settle()
        talk.editor.redo()
        expectEqual([desk.turns(prompt), [desk.card(prompt).text.plainText()]], [["Write it", "Shorter"], [""]])
        expectEqual(desk.says(prompt).prefix(2), ["Half", "stopped"])
        expectEqual(desk.button(prompt), "Run Again")
    },
    test("a blank put in a reply is filled in its own row, and once sent its card is said in the sentence; two cards are two runs") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt, card = desk.h.memo("It opens at 40%", "Zoom", at: CGPoint(x: 0, y: 900))
        desk.write("Now for {{change}}", on: prompt)
        expectEqual(desk.buttons(prompt).filter { $0.hasPrefix("change") }, ["change: drop a card, or @"])
        desk.fill(prompt, "change", with: [(card, "Zoom")])
        desk.run(prompt, [.text("Done"), .end(.endTurn)])
        expectEqual(desk.model.lastRequest?.messages.last?.text.contains("It opens at 40%"), true)
        expectEqual(desk.words(prompt).turns.last?.you, "Now for It opens at 40%", "a note's words stand in the sentence")
        expectEqual(desk.buttons(prompt).filter { $0.hasPrefix("change") }, [], "its row went with it")
        // The next has blanks of its own.
        desk.write("And {{change}}", on: prompt)
        expectEqual(desk.buttons(prompt).filter { $0.hasPrefix("change") }, ["change: drop a card, or @"])
        let other = desk.h.memo("It closes", "Close", at: CGPoint(x: 0, y: 1200))
        desk.fill(prompt, "change", with: [(card, "Zoom"), (other, "Close")])
        expectEqual(desk.button(prompt), "Reply 2")
        for words in ["a", "b"] { desk.model.queue(words) }
        desk.run(prompt)
        desk.over(prompt)
        expectEqual(desk.words(prompt).turns.last?.you, "And {{change}}", "several: the blank stays")
        expectEqual(desk.kept(prompt).map(\.text).sorted(), ["a", "b"])
        expectEqual(Set(desk.model.requests.suffix(2).map { $0.messages.prefix(4).map(\.text).joined(separator: "|") }), ["Write it|First|\(desk.model.requests[desk.model.requests.count - 1].messages[2].text)|Done"])
    },
    test("each of two answers goes on by itself: a reply to both is asked of each with what it said, and picking one replies to it alone") {
        let desk = try Desk(), prompt = desk.h.prompt("Say it", at: .zero)
        desk.models(["claude-opus-5-6", "claude-sonnet-5-6"], on: prompt)
        desk.model.fallback = { request in .success(ModelResponse(text: "\(request.model.id ?? "") \(request.messages.count)")) }
        desk.run(prompt)
        desk.over(prompt)
        desk.write("More", on: prompt)
        expectEqual(desk.button(prompt), "Reply 2")
        desk.run(prompt)
        desk.until { desk.card(prompt).turns.count == 2 && desk.board.runs(of: prompt) == nil && desk.kept(prompt).count == 2 }
        expectEqual(desk.kept(prompt).map(\.text).sorted(), ["claude-opus-5-6 3", "claude-sonnet-5-6 3"])
        for request in desk.model.requests.suffix(2) { expectEqual(request.messages[1].text, "\(request.model.id ?? "") 1", "its own words, not the other's") }
        try desk.press("Claude Opus 5.6, finished", on: prompt)
        desk.write("And more", on: prompt)
        expectEqual(desk.button(prompt), "Reply")
        desk.run(prompt)
        desk.over(prompt)
        @MainActor func asked() -> [String] { desk.kept(prompt).filter { !$0.passed }.map(\.text) }
        expectEqual(asked(), ["claude-opus-5-6 5"])
        expectEqual(desk.kept(prompt).map(\.passed), [false, true], "the other was passed over")
        expectEqual(desk.words(prompt).turns.map { $0.claude.first { $0.hasPrefix("claude-") } }, ["claude-opus-5-6 1", "claude-opus-5-6 3", "claude-opus-5-6 5"], "all of what it went on from")
        // The other was left where it was.
        desk.write("On", on: prompt)
        expectEqual(desk.button(prompt), "Reply")
        desk.run(prompt)
        desk.over(prompt)
        expectEqual(asked(), ["claude-opus-5-6 7"])
        desk.models(["claude-haiku-5-5"], on: prompt)
        desk.write("And on", on: prompt)
        desk.run(prompt)
        desk.over(prompt)
        expectEqual(asked(), ["claude-haiku-5-5 9"], "another model goes on from it")
        // Back among them all, the one that went on by itself says how far it has got, and a reply to all still goes to the other.
        try desk.press("Claude Haiku 5.5, all runs", on: prompt)
        expectEqual(desk.says(prompt), ["Claude Opus 5.6 5 turns", "Claude Sonnet 5.6 0.0 s"])
        desk.models(["claude-opus-5-6", "claude-sonnet-5-6"], on: prompt)
        desk.write("Both", on: prompt)
        expectEqual(desk.button(prompt), "Reply 2")
        desk.run(prompt)
        desk.over(prompt)
        expectEqual(asked().sorted(), ["claude-opus-5-6 11", "claude-sonnet-5-6 5"], "each from where it got to")
    },
])

@MainActor let turnTests = Suite("One turn of a prompt", [
    test("your words are opened by a press on them, by Return, and by Edit in the menu; what follows is faint and the button asks again up to there") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt, turns = desk.card(prompt).turns.map(\.id)
        desk.answer(prompt, to: "Shorter", "Second")
        let whole = desk.count(prompt)
        try desk.press("You: Write it", on: prompt)
        let typing = try Typing(desk.h, prompt)
        expectEqual(typing.text.string, "Write it")
        expectEqual(desk.words(prompt).dimmed, desk.card(prompt).turns.map(\.id))
        expectEqual(desk.words(prompt).foot.last, "Run Again")
        expect(desk.words(prompt).foot.first != whole, "only as far as that turn: \(desk.words(prompt).foot)")
        typing.type(" well")
        expectEqual(desk.turns(prompt).first, "Write it", "kept apart till it's asked")
        // Escape, and it's as it was.
        typing.press("\u{1b}", 53)
        expectEqual(talk.editor.editingShapeID, nil)
        expectEqual([desk.words(prompt).turns.first?.you, desk.words(prompt).dimmed.description, desk.count(prompt)], ["Write it", "[]", whole])
        try talk.onto("You")
        desk.h.key("\r")
        expectEqual(talk.editor.editingShapeID, prompt)
        let again = try Typing(desk.h, prompt)
        expectEqual(again.text.string, "Write it")
        again.type(" well")
        desk.model.queue(script: [.text("Anew"), .end(.endTurn)])
        again.text.onCommit?()
        desk.until { desk.latest(prompt) == "Anew" }
        expectEqual(desk.turns(prompt), ["Write it well"], "what followed was said to another answer")
        expect(desk.card(prompt).turns[0].id != turns[0], "asked anew, a turn of its own")
        expectEqual(desk.model.lastRequest?.messages.map(\.text), ["Write it well"])
        talk.editor.undo()
        expectEqual(desk.turns(prompt), ["Write it", "Shorter"])
        expectEqual(desk.words(prompt).turns.map { $0.claude.first { !$0.hasPrefix("loaded") && !$0.hasPrefix("read") } }, ["First", "Second"], "with their answers")
    },
    test("an opened turn's rows are as the reply's: pressed, reached with Tab and let go on, and the turn stays open for it") {
        let desk = try Desk(), h = desk.h, editor = desk.editor, one = h.memo("dry", "tone", at: CGPoint(x: 1200, y: 0)), two = h.memo("warm", "warmth", at: CGPoint(x: 1200, y: 300))
        let prompt = h.prompt("Say {{what}} in {{how}}", at: CGPoint(x: 700, y: 0))
        desk.fill(prompt, "what", with: [(one, "tone")])
        desk.fill(prompt, "how", with: [(one, "tone")])
        desk.answer(prompt, "First")
        @MainActor func rows() -> [ShapePart] { editor.shapeParts(of: prompt).filter { $0.title.hasPrefix("what:") || $0.title.hasPrefix("how:") } }
        @MainActor func open() throws -> Typing {
            try desk.press(require(desk.buttons(prompt).first { $0.hasPrefix("You: ") }), on: prompt)
            return try Typing(h, prompt)
        }
        @MainActor func held(_ name: String) -> [ShapeID]? { desk.card(prompt).edits.first?.values(of: name).map(\.card) }
        @MainActor func click(_ point: CGPoint) {
            h.press(at: point)
            h.release()
            desk.settle()
        }
        expectEqual(rows().count, 0)
        // Tab, to the first of them and on, and back into its words.
        try open().text.doCommand(by: #selector(NSResponder.insertTab(_:)))
        desk.settle()
        expectEqual(editor.editingShapeID, nil)
        expectEqual(rows().map(\.title), ["what: dry, from tone, note", "how: dry, from tone, note"])
        let what = try require(rows().first), how = try require(rows().last)
        expectEqual(editor.focusedPart?.title, what.title)
        h.key("\t")
        desk.settle()
        expectEqual(editor.focusedPart?.title, how.title)
        h.key(Chord(Key.tab, .shift))
        h.key(Chord(Key.tab, .shift))
        expectEqual(try Typing(h, prompt).text.string, "Say {{what}} in {{how}}")
        // A press on one opens its list.
        click(h.view(CGPoint(x: how.rect.midX, y: how.rect.midY)))
        let (field, window) = try listField(h)
        field.insertText("warm", replacementRange: NSRange(location: NSNotFound, length: 0))
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(held("how"), [one, two])
        field.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        window.close()
        editor.undo()
        expectEqual(held("how"), nil)
        // Escape folds it, and so does leaving its card.
        try open().press("\u{1b}", 53)
        expectEqual(rows().count, 0)
        _ = try open()
        click(h.view(CGPoint(x: 400, y: 600)))
        expectEqual(rows().count, 0)
        // A note taken up with it open is let go on its row.
        _ = try open()
        h.press(at: h.view(CGPoint(x: 1210, y: 310)))
        h.drag(to: h.view(CGPoint(x: 1000, y: 200)))
        desk.settle()
        h.drag(to: h.view(CGPoint(x: what.rect.midX, y: what.rect.midY)))
        h.release()
        desk.settle()
        expectEqual(held("what"), [one, two])
        expectEqual(desk.card(prompt).text, "", "and the reply has none of it")
        // And on its words, in them.
        editor.undo()
        let words = try open()
        let at = try require(editor.shapeContext.geometry(of: prompt)?.bounds)
        expectEqual(words.text.string, "Say {{what}} in {{how}}")
        h.press(at: h.view(CGPoint(x: 1210, y: 310)))
        h.drag(to: h.view(CGPoint(x: at.maxX - 20, y: what.rect.minY - 16)))
        expectEqual(desk.words(prompt).aim?.said, "Use warmth here")
        h.release()
        desk.settle()
        expectEqual(desk.card(prompt).edits.first?.text, "Say {{what}} in {{how}} {{warmth}}")
        expectEqual(held("warmth"), [two])
        expectEqual(rows().count, 2, "changed, it's as it would be asked")
    },
    test("clicked away from, the words over a turn stay, and Run Again asks them") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt
        try desk.press("You: Write it", on: prompt)
        try Typing(desk.h, prompt).type(" well")
        talk.editor.endEditing()
        expectEqual([desk.words(prompt).turns[0].you, desk.button(prompt)], ["Write it well", "Run Again"])
        desk.run(prompt, [.text("Anew"), .end(.endTurn)])
        expectEqual(desk.turns(prompt), ["Write it well"])
        expectEqual(desk.card(prompt).edits, [])
    },
    test("Run Again on a turn that isn't the last asks from it; ⌫ deletes from it; both leave the box as it is, and Undo has it back") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt
        desk.answer(prompt, to: "Shorter", "Second")
        desk.write("half a thought", on: prompt)
        talk.editor.undoHistory.seal()
        try talk.onto("You")
        desk.model.queue(script: [.text("Anew"), .end(.endTurn)])
        desk.h.hold(.command)
        desk.h.key("\r")
        desk.h.hold([])
        desk.until { desk.latest(prompt) == "Anew" && desk.board.runs(of: prompt) == nil }
        expectEqual([desk.turns(prompt), [desk.card(prompt).text.plainText()]], [["Write it"], ["half a thought"]])
        talk.editor.undo()
        expectEqual(desk.turns(prompt), ["Write it", "Shorter"])
        expectEqual(desk.latest(prompt), "Second")
        try talk.onto("You", 1)
        desk.h.key("\u{7f}")
        expectEqual([desk.turns(prompt), [desk.card(prompt).text.plainText()]], [["Write it"], ["half a thought"]])
        expectEqual(talk.editor.undoHistory.undoName, "Delete from Here")
        expectEqual(desk.latest(prompt), "First")
        talk.editor.undo()
        expectEqual(desk.latest(prompt), "Second")
        try talk.onto("You")
        desk.h.key("\u{7f}")
        expectEqual(desk.turns(prompt), [])
        expect(talk.editor.document[prompt] != nil, "the card stays")
    },
    test("⌘C with the keys on a turn copies all it says, and with a card selected the card") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let talk = try Talk(pasteboard: pasteboard), desk = talk.desk
        for (who, words) in [("Claude", "First"), ("You", "Write it")] {
            try talk.onto(who)
            desk.h.hold(.command)
            desk.h.key("c")
            desk.h.hold([])
            expectEqual(pasteboard.string(forType: .string), words)
        }
        talk.editor.selection = nil
        talk.editor.selection = talk.prompt
        expectEqual(talk.editor.canPerform("copyTurn", on: [talk.prompt]), false)
    },
    test("its menu is the turn's it's opened over") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let talk = try Talk(pasteboard: pasteboard), desk = talk.desk, prompt = talk.prompt
        let you = try talk.half("You").rect, claude = try talk.half("Claude").rect
        for spot in [you.center, claude.center] {
            let menu = try require(desk.h.secondaryClick(at: desk.h.view(spot))).outline
            expectEqual(menu, ["Run Again", "Edit", "Continue on New Card", "—", "Keep as Note", "Keep Thread as Note", "Copy Answer", "—", "Delete from Here"], "all a turn can do")
        }
        let foot = try require(talk.editor.shapeParts(of: prompt).first { $0.id == AnyHashable("sent") }).rect
        let menu = try require(desk.h.secondaryClick(at: desk.h.view(CGPoint(x: foot.midX, y: foot.minY - 12)))).outline
        expect(menu.contains("Turn Over") && menu.contains("Keep as Note") && menu.contains("Delete"), "the card's own, off its turns: \(menu)")
        expect(!menu.contains("Delete from Here") && !menu.contains("Edit"), "\(menu)")
        desk.runs.turn(prompt)
        let back = try require(desk.h.secondaryClick(at: desk.h.view(you.center))).outline
        expect(back.contains("Turn Over") && !back.contains("Delete from Here"), "what's sent has no turns: \(back)")
    },
    test("a locked prompt is read, copied and turned, and nothing of it is changed") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt
        talk.editor.transact("Lock") { $0.update(prompt) { $0[Frozen.self] = true } }
        let before = talk.editor.document
        try talk.onto("You")
        for command in ["editTurn", "deleteFromTurn", "runFromTurn"] as [CanvasCommand] { talk.editor.perform(command, on: [prompt]) }
        desk.run(prompt)
        desk.settle()
        expectEqual(talk.editor.document, before)
        expectEqual(desk.model.requests.count, 1)
        desk.runs.turn(prompt)
        expect(desk.board.look(of: prompt).isTurned)
    },
])

@MainActor let threadLayoutTests = Suite("A prompt's thread on its card", [
    test("only the foot moves: a word coming, a reply written and a turn added leave what's above them where it was") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt
        let you = try talk.half("You").rect, claude = try talk.half("Claude").rect, tall = try talk.tall()
        desk.write("Shorter,\nand say\nwhat someone sees", on: prompt)
        expect(try talk.tall() > tall)
        expectEqual([try talk.half("You").rect, try talk.half("Claude").rect], [you, claude])
        desk.model.queue(script: [.text("One\ntwo"), .hold, .text("\nthree\nfour"), .end(.endTurn)])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        let second = try talk.half("You", 1).rect, half = try talk.tall()
        desk.model.release()
        desk.over(prompt)
        expect(try talk.tall() > half)
        expectEqual([try talk.half("You").rect, try talk.half("Claude").rect, try talk.half("You", 1).rect], [you, claude, second])
        expectEqual(try require(talk.editor.shapeContext.frame(of: prompt)).minY, 0)
    },
    test("past 40 lines the oldest turns are a line each, eight of them, and the rest one line; each opens where it is, and what's found of it does") {
        let desk = try Desk(), prompt = desk.h.prompt("", at: .zero)
        let answer = String(repeating: "A line that goes on.\n", count: 5)
        for index in 1...12 { desk.answer(prompt, to: "Ask \(index)", answer) }
        let words = desk.words(prompt)
        expect(words.turns.last?.you == "Ask 12" && words.turns.count < 6, "\(words.turns.map(\.you))")
        let folded = 12 - words.turns.count
        expectEqual(words.folds.count, folded > 8 ? 9 : folded, "\(words.folds)")
        if folded > 8 { expectEqual(words.folds.first, "\(folded - 8) earlier turns") }
        let tall = words.height
        let line = try require(words.folds.last)
        try desk.press(line, on: prompt)
        expectEqual(desk.words(prompt).turns.count, words.turns.count + 1)
        expect(desk.words(prompt).height > tall)
        expect(line.hasPrefix("Open "), line)
        try desk.press(line.replacingOccurrences(of: "Open ", with: "Close "), on: prompt)
        expectEqual(desk.words(prompt).height, tall)
        if folded > 8 {
            try desk.press(try require(words.folds.first), on: prompt)
            expectEqual(desk.words(prompt).folds.count, folded + 1)
        }
    },
    test("Find finds what a folded turn says, yours and the answer, opens the turn it goes to, and folds it again as it closes") {
        let desk = try Desk(), prompt = desk.h.prompt("", at: .zero)
        let answer = String(repeating: "A line that goes on.\n", count: 5)
        desk.answer(prompt, to: "Ask of the xylophone", "The quokka answers.\n" + answer)
        for index in 2...6 { desk.answer(prompt, to: "Ask \(index)", answer) }
        let shut = desk.words(prompt)
        expect(!shut.turns.contains { $0.you == "Ask of the xylophone" }, "\(shut.turns.map(\.you))")
        let find = try require(desk.editor.find)
        for word in ["xylophone", "quokka"] {
            find.open()
            find.query = word
            while find.isIndexing { desk.h.wait(0) }
            _ = try awaitResult { await find.settled() }
            desk.until { desk.words(prompt).turns.contains { $0.you == "Ask of the xylophone" } }
            expectEqual(find.total, 1, word)
            find.close()
            desk.until { desk.words(prompt).height == shut.height }
        }
    },
    test("the last turn is never folded, however long its answer") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.answer(prompt, String(repeating: "A line that goes on.\n", count: 90))
        expectEqual(desk.words(prompt).folds, [])
        expectEqual(desk.words(prompt).turns.count, 1)
    },
    test("an arrow from a skill comes in level, 28 under the card's top, however tall the card gets") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt
        @MainActor func met() throws -> [CGPoint] { try require(talk.editor.shapeContext.geometry(of: prompt)).entries.map(\.point) }
        let frame = try require(talk.editor.shapeContext.frame(of: prompt))
        expectEqual(try met(), [CGPoint(x: frame.minX, y: frame.minY + 28), CGPoint(x: frame.maxX, y: frame.minY + 28)])
        let before = try met()
        desk.answer(prompt, to: "More", "One\ntwo\nthree\nfour\nfive")
        desk.runs.turn(prompt)
        expectEqual(try met(), before)
    },
    test("what it would send is pressed for the back, and the card stays picked") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt
        let count = try require(talk.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("about") })
        talk.editor.selection = prompt
        desk.h.click(at: CGPoint(x: count.rect.midX, y: count.rect.midY))
        desk.h.wait(1000)
        expectEqual(talk.editor.promptBoard?.look(of: prompt).isTurned, true)
        expectEqual(talk.editor.selection, prompt)
        talk.editor.promptBoard?.look(at: prompt) { $0.isTurned = false }
        try desk.press(count.title, on: prompt)
        desk.h.wait(1000)
        expectEqual(talk.editor.promptBoard?.look(of: prompt).isTurned, true)
    },
    test("each answer has a dot beside it, the last one's shown, an earlier one's where the pointer is; one comes from the answer it's beside") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt
        desk.answer(prompt, to: "Shorter", "Second")
        desk.model.queue(script: [.text("Half"), .hold, .end(.endTurn)])
        desk.write("More", on: prompt)
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        let parts = try require(talk.editor.shapeContext.geometry(of: prompt)).parts.filter(\.isConnectable)
        expectEqual(parts.count, 2, "none beside what's still being written")
        expectEqual(parts.map(\.rect.midY), [try talk.half("Claude").rect.midY, try talk.half("Claude", 1).rect.midY])
        desk.end([prompt])
    },
    test("VoiceOver: how many turns, how it stands and what skill, then each turn and who said it") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt
        desk.answer(prompt, to: "Shorter", "Second")
        let said = try require(talk.editor.accessibleDescription(of: prompt))
        expect(said.label.hasSuffix(", 2 turns, finished, commit-message"), said.label)
        expectEqual(said.value, nil, "each turn is said for itself")
        let halves = talk.editor.shapeParts(of: prompt).map(\.title).filter { $0.hasPrefix("You: ") || $0.hasPrefix("Claude: ") }
        expectEqual(halves, ["You: Write it", "Claude: First", "You: Shorter", "Claude: Second"])
        // One that didn't finish says how it stands, with words or with none.
        desk.write("More", on: prompt)
        desk.run(prompt, [.fail(.overloaded)] as [ScriptedStep])
        let failed = talk.editor.shapeParts(of: prompt).map(\.title).filter { $0.hasPrefix("You: ") || $0.hasPrefix("Claude: ") }
        expectEqual(Array(failed.suffix(2)), ["You: More", "Claude: \(LanguageModelError.overloaded.message)"])
    },
])

@MainActor let threadCopyTests = Suite("A prompt's thread copied", [
    test("a copy in the file has its turns and answers, and going on with one leaves the other; from another file it has its first words to ask, and none of the talk") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt
        desk.answer(prompt, to: "Shorter", "Second")
        let made = ShapeRecord(desk.card(prompt)), copy = made.id
        talk.editor.transact("Duplicate") { $0.insert(made) }
        expectEqual(desk.words(copy).turns.map(\.you), ["Write it", "Shorter"])
        expectEqual(desk.latest(copy), "Second")
        desk.answer(copy, to: "And", "Third")
        expectEqual([desk.latest(prompt), desk.latest(copy)], ["Second", "Third"])
        talk.editor.transact { $0.delete([prompt]) }
        expectEqual(desk.words(copy).turns.first?.claude.contains("First"), true, "the first's answers are the copy's too")

        let other = try Desk(), record = try require(talk.editor.document[copy])
        other.editor.transact("Paste") { $0.insert(record) }
        expectEqual([other.turns(copy), [other.card(copy).text.plainText(), other.button(copy) ?? ""]], [[], ["Write it", "Run"]])
        other.editor.undo()
        expectEqual(other.editor.document[copy], nil, "in the paste's own step")
    },
])

/// `Talk`, replied to once: two turns, each from the skill as it was.
@MainActor private func twice() throws -> Talk {
    let talk = try Talk()
    talk.desk.answer(talk.prompt, to: "Shorter", "Second")
    talk.editor.undoHistory.seal()
    return talk
}

extension Desk {
    /// What was asked, of the side of a talk that isn't Now.
    @MainActor fileprivate func before(_ prompt: ShapeID) -> [String] { card(prompt).before?.turns.map { $0.text.plainText() } ?? [] }
}

@MainActor let aroundTests = Suite("Around the skill", [
    test("an answer is from before a change of its skill, until it's taken back; the line under it goes to the page and marks what's new") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt
        let whole = try talk.tall()
        expectEqual(desk.button(prompt), "Run Again")
        desk.h.write(talk.main, "Say why.\nBriefly.\n")
        expectEqual(Array(desk.says(prompt).suffix(3)), ["First", "from before your change", "changed SKILL.md, 1 added"])
        expect(try talk.tall() > whole, "the card made room")
        expect(desk.buttons(prompt).contains("Claude: First, from before your change"), "\(desk.buttons(prompt))")
        talk.editor.selection = prompt
        try desk.press("changed SKILL.md, 1 added", on: prompt)
        expectEqual(desk.board.newLines(of: talk.main), [1])
        expectEqual(talk.editor.selection, prompt, "gone to, not picked")
        talk.editor.undo()
        expectEqual(Array(desk.says(prompt).suffix(2)), ["First", "finished 0.0 s"])
        expectEqual(try talk.tall(), whole)
    },
    test("an answer is from before a change of a file it read and of a card its words name, and not of a file it never opened") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt
        desk.h.file("unread.md", "x", in: talk.skill, at: CGPoint(x: 24, y: 320))
        expectEqual(desk.says(prompt).last, "finished 0.0 s")
        desk.h.write(talk.examples, "Two")
        expectEqual(Array(desk.says(prompt).suffix(2)), ["from before your change", "changed examples.md, 1 added, 1 removed"])
        desk.h.write(talk.examples, "One")
        expectEqual(desk.says(prompt).last, "finished 0.0 s")
        // A note in a blank, and then other words on it.
        let note = desk.h.memo("cats", "Notes", at: CGPoint(x: 1200, y: 0)), asked = desk.h.prompt("On {{it}}", at: CGPoint(x: 1200, y: 400))
        desk.fill(asked, with: [(note, "Notes")])
        desk.answer(asked, "Purr")
        expectEqual(desk.says(asked).last, "finished 0.0 s")
        talk.editor.transact { $0.update(note) { record in record.modify(as: Memo.self) { $0.props.text = "dogs" } } }
        expectEqual(Array(desk.says(asked).suffix(2)), ["from before your change", "changed Notes, 1 added, 1 removed"])
        expectEqual(desk.button(asked), "Run Again")
    },
    test("Run Again asks from the first turn a change reaches, once it reaches the last; what it takes the place of is Before") {
        let talk = try twice(), desk = talk.desk, prompt = talk.prompt, turns = desk.card(prompt).turns.map(\.id)
        desk.h.write(talk.main, "Say why, briefly.\n")
        expectEqual(desk.words(prompt).turns.map { $0.claude.contains("from before your change") }, [true, true])
        desk.answer(prompt, "Again")
        expectEqual(desk.turns(prompt), ["Write it"], "from the first")
        expectEqual(desk.before(prompt), ["Write it", "Shorter"])
        expectEqual(desk.card(prompt).before?.from, 0)
        expectEqual(desk.says(prompt).first, "Now")
        // Before shows what was, with its answers, and the button asks where they part.
        try desk.press("Before", on: prompt)
        expectEqual(desk.words(prompt).turns.map(\.you), ["Write it", "Shorter"])
        expect(desk.words(prompt).turns[0].claude.contains("First"), "\(desk.words(prompt).turns)")
        expectEqual(desk.button(prompt), "Run Again")
        expect(desk.buttons(prompt).contains("Before, shown"), "\(desk.buttons(prompt))")
        try desk.press("Now", on: prompt)
        expectEqual(desk.words(prompt).turns.map(\.you), ["Write it"])
        expect(!turns.contains(desk.card(prompt).turns[0].id), "asked anew")
        expectEqual(desk.board.look(of: prompt).showsBefore, false)
    },
    test("Find finds what only Before says, shows Before for it, and Now again as it closes") {
        let talk = try twice(), desk = talk.desk, prompt = talk.prompt
        desk.h.write(talk.main, "Say why, briefly.\n")
        desk.answer(prompt, "Again")
        expectEqual(desk.turns(prompt), ["Write it"])
        let find = try require(desk.editor.find)
        find.open()
        find.query = "Shorter"
        while find.isIndexing { desk.h.wait(0) }
        _ = try awaitResult { await find.settled() }
        desk.until { desk.board.look(of: prompt).showsBefore }
        expectEqual(find.total, 1)
        expectEqual(desk.words(prompt).turns.map(\.you), ["Write it", "Shorter"])
        find.close()
        desk.until { !desk.board.look(of: prompt).showsBefore }
    },
    test("a run that fails never pushes out a good answer: it stays in Before, and is what the prompt still says") {
        let talk = try Talk(), desk = talk.desk, prompt = talk.prompt
        desk.h.write(talk.main, "Say why, briefly.\n")
        desk.model.queue(.network("x"))
        desk.run(prompt)
        desk.over(prompt)
        expectEqual(desk.kept(prompt).map(\.outcome), [.failed])
        expectEqual(desk.latest(prompt), "First")
        expectEqual(desk.button(prompt), "Retry")
        // Tried again, it takes the place of what never came, and Before is still the good one.
        desk.answer(prompt, "Second")
        expectEqual(desk.latest(prompt), "Second")
        try desk.press("Before", on: prompt)
        expect(desk.says(prompt).contains("First"), "\(desk.says(prompt))")
    },
    test("a reply to Before goes on from it, which makes it Now, and what was Now is Before") {
        let talk = try twice(), desk = talk.desk, prompt = talk.prompt
        desk.write("Longer", on: prompt)
        expectEqual(desk.button(prompt), "Reply")
        // Its second turn asked anew: the two part there.
        desk.write("", on: prompt)
        try desk.press("You: Shorter", on: prompt)
        let typing = try Typing(desk.h, prompt)
        typing.text.selectAll(nil)
        typing.type("Warmer")
        desk.model.queue("Warm")
        typing.text.onCommit?()
        desk.over(prompt)
        desk.settle()
        expectEqual(talk.editor.editingShapeID, nil)
        expectEqual(desk.turns(prompt), ["Write it", "Warmer"])
        expectEqual(desk.before(prompt), ["Shorter"])
        expectEqual(desk.card(prompt).before?.from, 1)
        try desk.press("Before", on: prompt)
        desk.answer(prompt, to: "Thanks", "Welcome")
        expectEqual(desk.turns(prompt), ["Write it", "Shorter", "Thanks"])
        expectEqual(desk.before(prompt), ["Warmer"])
        expectEqual(desk.model.requests.last?.messages.map(\.text), ["Write it", "First", "Shorter", "Second", "Thanks"])
        // A reply to Now parts nothing.
        desk.answer(prompt, to: "More", "Much")
        expectEqual(desk.before(prompt), ["Warmer"])
    },
    test("↑ in the empty box brings back what was said next last time") {
        let talk = try twice(), desk = talk.desk, prompt = talk.prompt
        desk.h.write(talk.main, "Say why, briefly.\n")
        desk.answer(prompt, "Again")
        let typing = try Typing(desk.h, prompt)
        typing.press("\u{F700}", 126)
        expectEqual(typing.text.string, "Shorter")
        expectEqual(desk.card(prompt).text.plainText(), "Shorter")
        // With words in it ↑ is the caret's.
        typing.press("\u{F700}", 126)
        expectEqual(typing.text.string, "Shorter")
    },
    test("Delete from Here takes the turn and what followed, of the side shown alone: Now's new try gives way to what was before it") {
        let talk = try twice(), desk = talk.desk, prompt = talk.prompt
        desk.h.write(talk.main, "Say why, briefly.\n")
        desk.answer(prompt, "Again")
        try desk.press("Before", on: prompt)
        try talk.onto("You", 1)
        talk.editor.perform("deleteFromTurn", on: [prompt])
        expectEqual(desk.before(prompt), ["Write it"])
        expectEqual(desk.turns(prompt), ["Write it"])
        try desk.press("Now", on: prompt)
        let was = desk.card(prompt).before?.turns.map(\.id)
        try talk.onto("You")
        talk.editor.perform("deleteFromTurn", on: [prompt])
        expectEqual(desk.card(prompt).turns.map(\.id), was, "what was before the new try is the talk")
        expect(desk.card(prompt).before == nil)
        expectEqual(desk.says(prompt).contains("First"), true, "\(desk.says(prompt))")
        try talk.onto("You")
        talk.editor.perform("deleteFromTurn", on: [prompt])
        expectEqual(desk.turns(prompt), [])
    },
    test("Delete from Here on a turn both sides share takes both, and on one past where they part leaves what was Before") {
        let talk = try twice(), desk = talk.desk, prompt = talk.prompt
        // The second is asked anew, and answered, then replied to: they part after the first.
        try talk.onto("You", 1)
        desk.model.queue("Anew")
        talk.editor.perform("runFromTurn", on: [prompt])
        desk.until { desk.latest(prompt) == "Anew" && desk.board.runs(of: prompt) == nil }
        desk.answer(prompt, to: "More", "Much")
        try talk.onto("You", 2)
        talk.editor.perform("deleteFromTurn", on: [prompt])
        expectEqual([desk.turns(prompt), desk.before(prompt)], [["Write it", "Shorter"], ["Shorter"]])
        try talk.onto("You")
        talk.editor.perform("deleteFromTurn", on: [prompt])
        expectEqual(desk.turns(prompt), [])
        expect(desk.card(prompt).before == nil)
    },
    test("Continue on New Card puts the talk up to a turn on a card under it, on the same skill, in one step") {
        let talk = try twice(), desk = talk.desk, prompt = talk.prompt, editor = talk.editor
        let first = desk.card(prompt).turns[0].id
        @MainActor func made() -> [ShapeID] { editor.document.shapes.filter { $0.kind == PromptCard.kind && $0.id != prompt }.map(\.id) }
        let spot = try talk.half("Claude").rect.center
        let menu = try require(desk.h.secondaryClick(at: desk.h.view(spot))).outline
        expectEqual(menu, ["Run Again", "Edit", "Continue on New Card", "—", "Keep as Note", "Keep Thread as Note", "—", "Delete from Here"],
                    "what asks it again, what's kept of it, what takes it away")
        try talk.onto("Claude")
        editor.perform("continueFromTurn", on: [prompt])
        let card = try require(made().first)
        expectEqual(desk.turns(card), ["Write it"])
        expectEqual(desk.card(card).turns[0].id, first, "its answers are the same ones")
        expectEqual(desk.says(card).contains("First"), true, "\(desk.says(card))")
        expectEqual(editor.skills(triedBy: card), [talk.skill])
        expectEqual(editor.selection, card)
        let under = try require(editor.shapeContext.frame(of: card)), over = try require(editor.shapeContext.frame(of: prompt))
        expect(under.minY > over.maxY && under.minX == over.minX, "\(over) then \(under)")
        desk.answer(card, to: "Another way", "Third")
        expectEqual(desk.model.requests.last?.messages.map(\.text), ["Write it", "First", "Another way"])
        expectEqual(desk.turns(prompt), ["Write it", "Shorter"], "the one it came from is as it was")
        editor.undo()
        editor.undo()
        editor.undo()
        expectEqual(made(), [], "one step put it there")
        // From your half of the first turn there's nothing before it: its words are written on the new card.
        try talk.onto("You")
        editor.perform("continueFromTurn", on: [prompt])
        let blank = try require(made().first)
        expectEqual([desk.turns(blank), [desk.card(blank).text.plainText()]], [[], ["Write it"]])
    },
    test("⇧⏎ on a turn continues from it, and on the card makes a prompt beside it") {
        let talk = try twice(), desk = talk.desk, prompt = talk.prompt, editor = talk.editor
        @MainActor func cards() -> [ShapeID] { editor.document.shapes.filter { $0.kind == PromptCard.kind && $0.id != prompt }.map(\.id) }
        try talk.onto("Claude", 1)
        desk.h.hold(.shift)
        desk.h.key("\r")
        desk.h.hold([])
        expectEqual(desk.turns(try require(cards().first)), ["Write it", "Shorter"])
        editor.undo()
        editor.selectedShapeIDs = []
        editor.selectedShapeIDs = [prompt]
        desk.h.hold(.shift)
        desk.h.key("\r")
        desk.h.hold([])
        expectEqual(desk.turns(try require(cards().first)), [])
    },
])

