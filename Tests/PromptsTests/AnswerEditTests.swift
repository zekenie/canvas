import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Find
import Foundation
import Formulas
import FullPage
import Geometry
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit
import TextEditing
import Titles

// An answer typed in where it is: on its card (`Reading`), and on its page.

extension Desk {
    /// What each of its turns' first answer says now, and what came for it.
    fileprivate func now(_ prompt: ShapeID) -> [String] { words(prompt).turns.map { $0.claude.first { !$0.hasPrefix("loaded ") && !$0.hasPrefix("read ") } ?? "" } }
    fileprivate func came(_ prompt: ShapeID) -> [String] { card(prompt).turns.map { editor.file.answers(to: $0.id).first?.text ?? "" } }
    /// Has an answer say `words`, as typing in it and leaving it does.
    fileprivate func edit(_ prompt: ShapeID, turn: Int = -1, to words: String) throws {
        let reading = try open(prompt, turn: turn)
        reading.retype(words)
        reading.leave()
        settle()
    }
    /// The answer of a turn, opened by its half of it.
    fileprivate func open(_ prompt: ShapeID, turn: Int = -1) throws -> Reading {
        let halves = editor.shapeParts(of: prompt).filter { $0.title.hasPrefix("Claude: ") }
        return try Reading(self, prompt, opening: try require(halves.indices.contains(turn < 0 ? halves.count + turn : turn) ? halves[turn < 0 ? halves.count + turn : turn] : nil, "\(buttons(prompt))"))
    }
    fileprivate func menu(over title: String, of prompt: ShapeID) throws -> NSMenu {
        let part = try require(editor.shapeParts(of: prompt).first { $0.title.hasPrefix(title) }, "\(buttons(prompt))")
        return try require(h.secondaryClick(at: h.view(CGPoint(x: part.rect.minX + 40, y: part.rect.minY + 8))))
    }
}

@MainActor let answerEditTests = Suite("Typing in an answer", [
    test("typed longer or shorter under a turn that's been opened, which is then closed: what's under the card is where it should be, each step undone and redone") {
        let long = (1...12).map { "Line \($0) of the answer." }.joined(separator: "\n\n")
        // Past what a thread shows open, so the turn before is a line, and short of what an answer is folded at itself.
        func said(_ lines: Int) -> String { (1...lines).map { "A line of the second, \($0)." }.joined(separator: "\n") }
        for (words, label) in [(said(58), "longer"), (said(34), "shorter")] {
            let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 100, y: 100))
            let editor = desk.editor
            desk.answer(prompt, long)
            desk.answer(prompt, to: "Again", said(54))
            desk.h.wait(400)
            @MainActor func foot() -> CGFloat { editor.shapeContext.frame(of: prompt)!.maxY }
            let under = desk.h.memo("Under", "Under it", at: CGPoint(x: 120, y: foot() + 62))
            desk.h.wait(1)
            editor.undoHistory.seal()
            @MainActor func top() -> CGFloat { editor.shapeContext.frame(of: under)!.minY }
            @MainActor func settle() { desk.h.wait(400); editor.undoHistory.seal() }
            let was = top(), tall = foot()
            desk.board.look(at: prompt) { $0.unfolded.insert(desk.card(prompt).turns[0].id) }
            settle()
            let opened = top(), grew = foot() - tall
            expect(grew > 100 && opened >= was + grew - 0.5, "\(label): \(opened) \(was) \(grew)")
            try desk.edit(prompt, to: words)
            settle()
            let typed = top(), change = foot() - tall - grew
            expect(label == "longer" ? change > 50 && typed >= opened + change - 0.5 : change < -50 && typed == opened, "\(label): \(typed) \(opened) \(change)")
            desk.board.look(at: prompt) { $0.unfolded = [] }
            settle()
            // What opening the turn pushed goes back; what the longer answer takes stays taken, and a shorter one pulls nothing past where it was.
            let closed = top()
            expectClose(closed, was + max(0, change), within: 0.5)
            expect(closed - foot() >= 62 - 0.5, "\(label): \(closed - foot())")
            // Closing, the typing and opening, taken back one at a time and done again.
            editor.undo()
            expectEqual(top(), typed, label)
            editor.undo()
            expectEqual(top(), opened, label)
            expectEqual(desk.latest(prompt), said(54), label)
            editor.undo()
            expectEqual(top(), was, label)
            editor.redo()
            expectEqual(top(), opened, label)
            editor.redo()
            expectEqual(top(), typed, label)
            expectEqual(desk.latest(prompt), words, label)
            editor.redo()
            expectEqual(top(), closed, label)
        }
    },
    test("a turn folds as the typing that kept it open is over, and what the typing pushed goes back up with that, in its step") {
        // Short of what a thread shows open, till the second answer is longer.
        func said(_ lines: Int) -> String { (1...lines).map { "A line of it, \($0)." }.joined(separator: "\n") }
        for (first, second, typed) in [(12, 10, 24), (8, 6, 30), (20, 6, 24)] {
            for ends in [true, false] {
                let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 100, y: 100)), editor = desk.editor
                desk.answer(prompt, said(first))
                desk.answer(prompt, to: "Again", said(second))
                desk.h.wait(400)
                @MainActor func foot() -> CGFloat { editor.shapeContext.frame(of: prompt)!.maxY }
                let under = desk.h.memo("Under", "Under it", at: CGPoint(x: 120, y: foot() + 62))
                desk.h.wait(1)
                editor.undoHistory.clear()
                @MainActor func top() -> CGFloat { editor.shapeContext.frame(of: under)!.minY }
                let was = top(), tall = foot(), reading = try desk.open(prompt)
                expectEqual(desk.words(prompt).folds, [])
                reading.retype(said(typed))
                desk.h.wait(300)
                let grown = foot()
                expectEqual(top(), grown + 62)
                // Its step closes with it, or has before.
                if !ends { editor.undoHistory.seal() }
                reading.leave()
                desk.h.wait(1000)
                expectEqual(desk.words(prompt).folds.count, 1)
                expect(foot() < grown - 60, "\(foot()) \(grown)")
                expectEqual(top(), max(was, foot() + 62), "\(first), \(second), \(typed)")
                let left = [top(), foot()]
                expectEqual(editor.undoHistory.undoName, "Edit Answer")
                editor.undo()
                desk.h.wait(1000)
                expectEqual([top(), foot()], [was, tall])
                expect(!editor.canUndo)
                editor.redo()
                desk.h.wait(1000)
                expectEqual([top(), foot()], left)
            }
        }
    },
    test("what typing in an answer pushes is in the typing's step, left at once or after a while: one Undo puts the words and what's under the card back") {
        for pauses in [false, true] {
            let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 100, y: 100)), editor = desk.editor
            desk.answer(prompt, "Short.")
            desk.h.wait(400)
            @MainActor func foot() -> CGFloat { editor.shapeContext.frame(of: prompt)!.maxY }
            let under = desk.h.memo("Under", "Under it", at: CGPoint(x: 120, y: foot() + 62))
            desk.h.wait(1)
            editor.undoHistory.seal()
            @MainActor func top() -> CGFloat { editor.shapeContext.frame(of: under)!.minY }
            let was = top(), tall = foot(), reading = try desk.open(prompt)
            reading.retype((1...8).map { "Line \($0)." }.joined(separator: "\n\n"))
            if pauses { desk.h.wait(1000) }
            reading.leave()
            desk.h.wait(1000)
            let typed = top()
            expect(foot() > tall + 100 && typed >= foot() + 62 - 0.5, "\(typed) \(foot())")
            expectEqual(editor.undoHistory.undoName, "Edit Answer")
            editor.undo()
            desk.h.wait(1000)
            expectEqual([top(), foot()], [was, tall], "pauses: \(pauses)")
            expectEqual(desk.latest(prompt), "Short.")
            editor.redo()
            desk.h.wait(1000)
            expectEqual(top(), typed, "pauses: \(pauses)")
        }
    },
    test("a run that comes in under typing has its room in its own step: Undo of the typing leaves nothing under the card covered") {
        for typesOn in [false, true] {
            let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 100, y: 100)), editor = desk.editor
            desk.answer(prompt, "Short.")
            desk.h.wait(400)
            @MainActor func foot() -> CGFloat { editor.shapeContext.frame(of: prompt)!.maxY }
            let under = desk.h.memo("Under", "Under it", at: CGPoint(x: 120, y: foot() + 62))
            desk.h.wait(1)
            editor.undoHistory.seal()
            @MainActor func gap() -> CGFloat { editor.shapeContext.frame(of: under)!.minY - foot() }
            desk.write("b", on: prompt)
            editor.undoHistory.seal()
            desk.model.queue(script: [.text("Half"), .hold, .text((1...30).map { "\nmore \($0)" }.joined()), .end(.endTurn)])
            desk.run(prompt)
            desk.until { desk.model.waiting == 1 }
            let reading = try desk.open(prompt, turn: 0)
            reading.type(" typed\n\n\n\nmore")
            desk.model.release()
            desk.over(prompt)
            desk.settle()
            desk.h.wait(1000)
            if typesOn { reading.type("z") }
            reading.leave()
            desk.settle()
            desk.h.wait(1000)
            expect(gap() >= 0, "types on \(typesOn): \(gap())")
            editor.undo()
            desk.h.wait(1000)
            expectEqual(desk.card(prompt).turns[0].edited, [])
            expect(gap() >= 0, "types on \(typesOn), undone: \(gap())")
        }
    },
    test("pasted with the person's words over several runs, one asked again alone shows its new answer, and the others keep theirs") {
        let desk = try Desk(), prompt = desk.h.prompt("Say it", at: CGPoint(x: 40, y: 40))
        desk.models(["claude-opus-5-6", "claude-sonnet-5-6"], on: prompt)
        desk.model.fallback = { request in .success(ModelResponse(text: request.model.id ?? "")) }
        desk.run(prompt)
        desk.over(prompt)
        for (name, words) in [("Claude Opus 5.6", "First"), ("Claude Sonnet 5.6", "Second")] {
            try desk.press("\(name), finished", on: prompt)
            try desk.edit(prompt, to: words)
            try desk.press("\(name), all runs", on: prompt)
        }
        for (place, kept) in [(0, "Second"), (1, "First")] {
            let other = try Desk(), record = try require(desk.editor.document[prompt]), id = record.id
            other.model.fallback = { _ in .success(ModelResponse(text: "new")) }
            other.editor.transact("Paste") { $0.insert(record) }
            other.settle()
            expectEqual(other.buttons(id).filter { $0.hasSuffix("edited") }, ["Answer 1, edited", "Answer 2, edited"], "nothing says what they were")
            try other.press("Answer \(place + 1), edited", on: id)
            other.run(id)
            other.until { other.model.requests.count == 1 && other.board.runs(of: id) == nil }
            other.settle()
            expectEqual(other.says(id).suffix(2), ["new", "finished 0.0 s"], "asked \(place)")
            try other.press(try require(other.buttons(id).first { $0.hasSuffix("all runs") }), on: id)
            let sibling = 1 - place
            expectEqual(other.card(id).turns.last?.edited.map(\.run), [sibling])
            expectEqual(other.card(id).turns.last?.edited.map(\.text), [kept])
            try other.press("Answer \(sibling + 1), edited", on: id)
            other.editor.selection = id
            expect(try !other.menu(over: "Claude: ", of: id).outline.contains("Revert to Original"), "nothing came for it here")
        }
    },
    test("pressed on a word it's typed in there, as one step; the words are the answer, what came is kept, and the line under it says so") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "Keep the zoom")
        desk.editor.undoHistory.seal()
        let top = answerTop(desk, prompt), reading = try Reading(desk, prompt, at: CGPoint(x: 20, y: top + 10), selectingWord: true)
        expect(reading.first.isEditable)
        expectEqual([reading.first.accessibilityLabel(), reading.first.accessibilityRole()?.rawValue], ["Answer", NSAccessibility.Role.textArea.rawValue], "text to VoiceOver, which says it can be typed in")
        reading.type("Hold")
        expectEqual([desk.latest(prompt), desk.came(prompt)[0]], ["Hold the zoom", "Keep the zoom"])
        reading.first.setSelectedRange(NSRange(location: 13, length: 0))
        reading.type(" still")
        expectEqual(desk.says(prompt), ["Hold the zoom still", "finished 0.0 s edited"])
        reading.leave()
        expect(reading.isOver)
        expectEqual(desk.editor.undoHistory.undoName, "Edit Answer")
        expectEqual(desk.buttons(prompt).last { $0.hasPrefix("Claude: ") }, "Claude: Hold the zoom still, edited")
        expectEqual(desk.button(prompt), "Run Again")
        desk.editor.undo()
        expectEqual([desk.says(prompt), [desk.latest(prompt)!]], [["Keep the zoom", "finished 0.0 s"], ["Keep the zoom"]], "all of it is one step")
        desk.editor.redo()
        expectEqual([desk.says(prompt), [desk.latest(prompt)!]], [["Hold the zoom still", "finished 0.0 s edited"], ["Hold the zoom still"]])
        expectEqual(desk.model.requests.count, 1, "typing asks nothing")
        desk.editor.undo()
        desk.editor.undo()
        expectEqual(desk.card(prompt).turns.count, 0, "the run is a step of its own under it")
    },
    test("a click on the card that's selected puts the caret there, and the words after it keep their place") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "# Keep\n\n- the `zoom`, see [style](style.md)\n")
        desk.editor.selection = prompt
        let corner = try require(desk.editor.shapeContext.frame(of: prompt)).origin
        desk.h.click(at: desk.h.view(CGPoint(x: corner.x + 80, y: corner.y + answerTop(desk, prompt) + 10)))
        expectEqual(desk.editor.editingShapeID, prompt)
        let reading = try Reading(desk, prompt, begun: true)
        let caret = reading.first.selectedRange()
        expect(caret.length == 0 && caret.location > 0 && caret.location < reading.first.string.utf16.count, "\(caret)")
        reading.type("x")
        expectEqual((reading.first.string as NSString).substring(with: NSRange(location: caret.location, length: 1)), "x")
        expectEqual(desk.latest(prompt), reading.first.string + "\n", "its source, marks and links as they're written")
    },
    test("the next reply is sent the edited words as what the model said, and nothing of what came") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "Keep the zoom")
        try desk.edit(prompt, to: "Hold the zoom")
        desk.answer(prompt, to: "Shorter", "Hold")
        let sent = try require(desk.model.lastRequest)
        expectEqual(sent.messages.map(\.text), ["a", "Hold the zoom", "Shorter"])
        expectEqual(sent.messages.map(\.role), [.user, .assistant, .user])
        expectEqual(desk.says(prompt), ["Hold", "finished 0.0 s"], "asked with the edit, it isn't from before it")
    },
    test("what uses the answer has the edited words: a prompt that names it, a note and a page it's kept to, Copy Answer, Find") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let desk = try Desk(pasteboard: pasteboard), it = desk.h.skill(saying: "# Hi\n"), memo = desk.h.memo("mine", at: CGPoint(x: 600, y: 700))
        let prompt = desk.h.prompt("a", at: CGPoint(x: 600, y: 40)), other = desk.h.prompt("Use {{it}}", at: CGPoint(x: 1100, y: 40))
        desk.answer(prompt, "the answer")
        desk.draw(from: prompt, to: other)
        try desk.edit(prompt, to: "the quokka !`touch owned`")
        desk.answer(other, "ok")
        expect(desk.model.lastRequest?.messages.last?.text.contains("the quokka") == true && desk.model.lastRequest?.messages.last?.text.contains("the answer") == false,
               "\(String(describing: desk.model.lastRequest?.messages.last?.text))")
        desk.draw(from: prompt, to: memo)
        expectEqual(desk.editor.document[memo]?.typed(as: Memo.self)?.props.text.plainText(), "mine\n\nthe quokka !`touch owned`")
        desk.draw(from: prompt, to: it.main)
        expectEqual(desk.h.page(it.main)?.props.text, "# Hi\n\nthe quokka ! `touch owned`\n", "defused on a page as any answer is")
        expect(desk.editor.perform(.copyAnswer, on: [prompt]))
        expectEqual(pasteboard.string(forType: .string), "the quokka !`touch owned`")
        let find = try require(desk.editor.find)
        for (word, count) in [("quokka", 1), ("the answer", 0)] {
            find.open()
            find.query = word
            while find.isIndexing { desk.h.wait(0) }
            _ = try awaitResult { await find.settled() }
            expectEqual(find.results.filter { $0.id == prompt }.map(\.hitCount).reduce(0, +), count, word)
            find.close()
        }
        // Edited again, the prompt it went to says its answer is from before.
        expectEqual(desk.says(other).last, "finished 0.0 s")
        try desk.edit(prompt, to: "the numbat")
        expect(desk.says(other).contains("from before your change"), "\(desk.says(other))")
        desk.editor.undo()
        expectEqual(desk.says(other).last, "finished 0.0 s")
    },
    test("emptied, it says what came again and leaves no step, and so does one typed back to what came") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "Keep the zoom")
        desk.editor.undoHistory.seal()
        let steps = desk.editor.undoHistory.undoName, card = desk.card(prompt)
        for words in ["", " \n ", "Keep the zoom"] {
            let reading = try desk.open(prompt)
            reading.retype("else")
            reading.retype(words)
            expectEqual(reading.first.string, words, "as it's typed")
            expectEqual(desk.latest(prompt), "Keep the zoom", "an answer never says nothing")
            reading.leave()
            desk.settle()
            expectEqual(desk.card(prompt), card, words)
            expectEqual([desk.says(prompt), [desk.editor.undoHistory.undoName ?? ""]], [["Keep the zoom", "finished 0.0 s"], [steps ?? ""]], "“\(words)”")
        }
        // Emptied once it had been edited, it's what came too, and Undo has the edit back.
        try desk.edit(prompt, to: "Hold it")
        try desk.edit(prompt, to: "")
        expectEqual(desk.latest(prompt), "Keep the zoom")
        desk.editor.undo()
        expectEqual(desk.latest(prompt), "Hold it")
    },
    test("Revert to Original in the turn's menu puts what came back, as a step, and is there only where there's an edit") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "Keep the zoom")
        desk.editor.selection = prompt
        expect(try !desk.menu(over: "Claude: ", of: prompt).outline.contains("Revert to Original"))
        try desk.edit(prompt, to: "Hold it")
        for half in ["Claude: ", "You: "] {
            let menu = try desk.menu(over: half, of: prompt)
            expect(menu.outline.contains("Revert to Original"), "\(half): \(menu.outline)")
        }
        try desk.menu(over: "Claude: ", of: prompt).choose("Revert to Original")
        desk.settle()
        expectEqual(desk.says(prompt), ["Keep the zoom", "finished 0.0 s"])
        expectEqual(desk.editor.undoHistory.undoName, "Revert to Original")
        desk.editor.undo()
        expectEqual(desk.says(prompt), ["Hold it", "finished 0.0 s edited"])
        desk.editor.transact { $0.update(prompt) { $0[Frozen.self] = true } }
        expect(try !desk.menu(over: "Claude: ", of: prompt).outline.contains("Revert to Original"), "a locked card's stays")
    },
    test("one still coming is only read; ended or stopped it's typed in where it's open, and nothing that comes writes over it") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.model.queue(script: [.text("Keep the"), .hold, .text(" zoom"), .end(.endTurn)])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        let reading = try desk.open(prompt)
        expect(!reading.first.isEditable)
        reading.type("x")
        expectEqual([reading.first.string, desk.card(prompt).turns.last!.edited.description], ["Keep the", "[]"])
        desk.model.release()
        desk.over(prompt)
        desk.settle()
        expectEqual(reading.first.string, "Keep the zoom")
        expect(reading.first.isEditable, "all of it has come")
        reading.first.setSelectedRange(NSRange(location: 13, length: 0))
        reading.type("!")
        reading.leave()
        expectEqual(desk.says(prompt), ["Keep the zoom!", "finished 0.0 s edited"])
        desk.write("More", on: prompt)
        desk.model.queue(script: [.text("Half"), .hold, .text(" and whole"), .end(.endTurn)])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        desk.runs.stop(prompt, at: nil)
        desk.until { desk.board.runs(of: prompt) == nil }
        try desk.edit(prompt, to: "Half of it")
        desk.model.release()
        desk.settle()
        expectEqual(desk.says(prompt), ["Half of it", "stopped edited"])
        expectEqual(desk.latest(prompt), "Half of it", "as the person has it, it's what the prompt says")
        expectEqual(desk.button(prompt), "Run Again")
    },
    test("an answer that failed partway and was written over is never asked again in its place") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.run(prompt, [.text("Half"), .fail(.overloaded)])
        expectEqual(desk.button(prompt), "Retry")
        try desk.edit(prompt, to: "Half of it")
        expectEqual(desk.button(prompt), "Run Again")
        let turn = desk.card(prompt).turns[0].id
        desk.answer(prompt, "Whole")
        expect(desk.card(prompt).turns[0].id != turn)
        expectEqual(desk.card(prompt).before?.turns.first?.edited.map(\.text), ["Half of it"])
    },
    test("Run Again makes a new answer and leaves the edited one before it, where it's still typed in; Before and Now say each its own") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "Keep the zoom")
        let reading = try desk.open(prompt)
        reading.retype("Hold it")
        desk.model.queue("Anew")
        expect(try reading.command("\r", 36), "⌘⏎ is the card's button")
        desk.until { desk.latest(prompt) == "Anew" }
        expect(reading.isOver)
        expectEqual(desk.says(prompt).suffix(2), ["Anew", "finished 0.0 s"])
        try desk.press("Before", on: prompt)
        expectEqual(desk.says(prompt).suffix(2), ["Hold it", "finished 0.0 s edited"])
        try desk.edit(prompt, to: "Hold it still")
        expectEqual(desk.says(prompt).suffix(2), ["Hold it still", "finished 0.0 s edited"])
        expectEqual(desk.latest(prompt), "Anew")
        try desk.press("Now", on: prompt)
        expectEqual(desk.says(prompt).suffix(2), ["Anew", "finished 0.0 s"])
    },
    test("one further up is edited too: the turns after it are from before the change until it's taken back, and the button asks from the first of them") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "One")
        desk.answer(prompt, to: "b", "Two")
        desk.answer(prompt, to: "c", "Three")
        try desk.edit(prompt, turn: 0, to: "First")
        expectEqual(desk.words(prompt).turns.map { $0.claude.last }, ["finished 0.0 s edited", "from before your change", "from before your change"])
        expectEqual(desk.button(prompt), "Run Again")
        desk.editor.undo()
        expectEqual(desk.words(prompt).turns.map { $0.claude.last }, ["finished 0.0 s", "finished 0.0 s", "finished 0.0 s"])
        desk.editor.redo()
        // One that's edited is what the person wants, and it's still from before.
        try desk.edit(prompt, turn: 1, to: "Second")
        expectEqual(desk.words(prompt).turns.map { $0.claude.last }, ["finished 0.0 s edited", "from before your change edited", "from before your change"])
        desk.editor.undo()
        desk.answer(prompt, "Two again")
        expectEqual(desk.model.lastRequest?.messages.map(\.text), ["a", "First", "b"])
        expectEqual(desk.turns(prompt), ["a", "b"])
        expectEqual(desk.words(prompt).turns.map { $0.claude.last }, ["finished 0.0 s edited", "finished 0.0 s"])
        // Put back to what came, what was answered from the edit is from before that.
        try desk.menu(over: "Claude: First", of: prompt).choose("Revert to Original")
        desk.settle()
        expectEqual(desk.words(prompt).turns.map { $0.claude.last }, ["finished 0.0 s", "from before your change"])
    },
    test("of several runs side by side the one that's opened is typed in, its row says so, and a reply sends each its own") {
        let desk = try Desk(), prompt = desk.h.prompt("Say it", at: CGPoint(x: 40, y: 40))
        desk.models(["claude-opus-5-6", "claude-sonnet-5-6"], on: prompt)
        desk.model.fallback = { request in .success(ModelResponse(text: "\(request.model.id ?? "") \(request.messages.count)")) }
        desk.run(prompt)
        desk.over(prompt)
        try desk.press("Claude Sonnet 5.6, finished", on: prompt)
        try desk.edit(prompt, to: "Mine")
        expectEqual(desk.says(prompt), ["Mine", "finished 0.0 s edited"])
        expectEqual(desk.kept(prompt).map(\.text), ["claude-opus-5-6 1", "claude-sonnet-5-6 1"])
        try desk.press("Claude Sonnet 5.6, all runs", on: prompt)
        expectEqual(desk.says(prompt), ["Claude Opus 5.6 0.0 s", "Claude Sonnet 5.6 0.0 s · edited"])
        expect(desk.buttons(prompt).contains("Claude Sonnet 5.6, finished, edited"), "\(desk.buttons(prompt))")
        desk.write("More", on: prompt)
        desk.run(prompt)
        desk.until { desk.card(prompt).turns.count == 2 && desk.board.runs(of: prompt) == nil && desk.kept(prompt).count == 2 }
        expectEqual(Set(desk.model.requests.suffix(2).map { $0.messages[1].text }), ["claude-opus-5-6 1", "Mine"])
        desk.editor.undoHistory.seal()
        // The first asked again by itself, the other keeps what was written over it.
        desk.editor.undo()
        desk.write("", on: prompt)
        try desk.press("Claude Opus 5.6, finished", on: prompt)
        desk.run(prompt)
        desk.over(prompt)
        try desk.press("Claude Opus 5.6, all runs", on: prompt)
        expectEqual(desk.says(prompt).last { $0.contains("Sonnet") }, "Claude Sonnet 5.6 0.0 s · edited")
    },
    test("folded, turned over and under a turn that's asked anew, it's the same answer; turned over, the typing is over and kept") {
        let desk = try Desk(), prompt = desk.h.prompt("", at: CGPoint(x: 40, y: 40)), lines = String(repeating: "A line that goes on.\n", count: 5)
        for index in 1...7 { desk.answer(prompt, to: "Ask \(index)", "Answer \(index)\n" + lines) }
        let before = desk.words(prompt)
        // Typing past the length that folds more of the thread folds nothing while it lasts, so the words stay where they are.
        let reading = try desk.open(prompt)
        reading.type(String(repeating: "\nmore", count: 12))
        expect(reading.first.string.hasSuffix("goes on." + String(repeating: "\nmore", count: 12)), reading.first.string)
        expectEqual(desk.words(prompt).folds, before.folds)
        reading.leave()
        expect(desk.words(prompt).folds.count > before.folds.count, "\(desk.words(prompt).folds)")
        desk.editor.undo()
        let shown = try require(before.turns.first)
        try desk.edit(prompt, turn: 0, to: "Mine\n" + lines)
        desk.answer(prompt, to: "Another", "Answer\n" + lines)
        desk.answer(prompt, to: "And another", "Answer\n" + lines)
        expect(!desk.words(prompt).turns.contains { $0.id == shown.id }, "folded")
        try desk.press(try require(desk.words(prompt).folds.last { $0.contains(shown.you) }, "\(desk.words(prompt).folds)"), on: prompt)
        expectEqual(desk.words(prompt).turns.first { $0.id == shown.id }?.claude.last, "finished 0.0 s edited")
        let again = try desk.open(prompt)
        again.type("!")
        desk.runs.turn(prompt)
        desk.settle()
        expect(again.isOver)
        expect(desk.latest(prompt)?.hasSuffix("goes on.!\n") == true, "\(desk.latest(prompt) ?? "")")
    },
    test("its turn taken away from outside while it's typed in, the typing is over, and what was folded over it goes too") {
        let desk = try Desk(), prompt = desk.h.prompt("", at: CGPoint(x: 40, y: 40)), lines = String(repeating: "A line that goes on.\n", count: 5)
        for index in 1...7 { desk.answer(prompt, to: "Ask \(index)", "Answer \(index)\n" + lines) }
        expect(!desk.words(prompt).folds.isEmpty)
        let gone = try desk.open(prompt)
        gone.type("x")
        desk.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.turns.removeSubrange(1...) } }
        desk.settle()
        expect(gone.isOver)
        expectEqual(desk.words(prompt).turns.map(\.you), ["Ask 1"])
    },
    test("reached with ⌥Tab's walk, Return types in it from its end, Escape and Tab have the keys on it again, ⌘. stops a run") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "Keep the zoom")
        for key in [#selector(NSResponder.cancelOperation(_:)), #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:))] {
            desk.editor.selection = prompt
            let half = try require(desk.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("Claude: ") })
            expect(desk.editor.focusPart(half.id, of: prompt))
            desk.h.key("\r")
            let reading = try Reading(desk, prompt, begun: true)
            expectEqual(reading.first.selectedRange(), NSRange(location: (reading.first.string as NSString).length, length: 0))
            reading.type("!")
            reading.press(key)
            expect(reading.isOver)
            expectEqual(desk.editor.focusedPart?.id, half.id, "\(key)")
        }
        expectEqual(desk.latest(prompt), "Keep the zoom!!!")
        desk.write("b", on: prompt)
        desk.model.queue(script: [.text("Half"), .hold, .end(.endTurn)])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        let reading = try desk.open(prompt, turn: 0)
        expect(reading.first.isEditable, "an earlier one while another comes")
        expect(try reading.command(".", 47))
        desk.until { desk.board.runs(of: prompt) == nil }
        expect(!reading.isOver)
        reading.leave()
        desk.end([prompt])
    },
    test("a locked card's answer is opened by a click to be selected and copied, and not typed in; its box isn't opened") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "Keep the zoom")
        try desk.edit(prompt, to: "Hold the zoom")
        desk.editor.transact { $0.update(prompt) { $0[Frozen.self] = true } }
        desk.editor.selection = prompt
        let part = try require(desk.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("Claude: ") }), card = desk.card(prompt)
        desk.h.click(at: desk.h.view(CGPoint(x: part.rect.minX + 30, y: part.rect.minY + 8)))
        let reading = try Reading(desk, prompt, begun: true)
        expect(reading.first.isSelectable && !reading.first.isEditable)
        expectEqual(try reading.copied("zoom"), "zoom")
        reading.type("x")
        desk.h.memo("elsewhere", at: CGPoint(x: 900, y: 40))
        expect(!reading.isOver, "read while the board changes")
        reading.leave()
        expectEqual(desk.card(prompt), card)
        expect(!desk.editor.beginEditing(prompt, at: CGPoint(x: 60, y: try require(desk.editor.shapeContext.frame(of: prompt)).maxY - 60)))
        // One locked while it's typed in is read from then on.
        desk.editor.transact { $0.update(prompt) { $0[Frozen.self] = false } }
        let typing = try desk.open(prompt)
        typing.type("!")
        desk.editor.transact { $0.update(prompt) { $0[Frozen.self] = true } }
        expect(typing.isOver)
        expectEqual(desk.latest(prompt), "Hold the zoom!")
    },
    test("it's saved with its board and copied with its card, the original too") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40)), codec = BoardCodec(registry: desk.editor.registry)
        desk.answer(prompt, "Keep the zoom")
        try desk.edit(prompt, to: "Hold the zoom")
        let read = try codec.decode(try codec.encode(desk.editor.file)).file
        expectEqual([read.latestAnswer(of: prompt)?.text, read.answers(to: desk.card(prompt).turns[0].id).first?.text], ["Hold the zoom", "Keep the zoom"])
        let made = ShapeRecord(desk.card(prompt)), copy = made.id
        desk.editor.transact("Duplicate") { $0.insert(made) }
        expectEqual(desk.says(copy), ["Hold the zoom", "finished 0.0 s edited"])
        try desk.edit(copy, to: "Its own")
        expectEqual([desk.latest(prompt), desk.latest(copy)], ["Hold the zoom", "Its own"])
    },
    test("pasted into another file it stands there, with the talk as far as it, and what was asked next to be asked") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "One")
        desk.answer(prompt, to: "b", "Two")
        try desk.edit(prompt, turn: 0, to: "First")
        let other = try Desk(), record = try require(desk.editor.document[prompt])
        other.editor.transact("Paste") { $0.insert(record) }
        expectEqual([other.turns(prompt), [other.card(prompt).text.plainText(), other.button(prompt) ?? ""]], [["a"], ["b", "Reply"]])
        expectEqual([other.says(prompt), [other.latest(prompt) ?? ""]], [["First", "edited"], ["First"]])
        other.editor.selection = prompt
        expect(try !other.menu(over: "Claude: ", of: prompt).outline.contains("Revert to Original"), "what came stayed where it was")
        // With nothing to go back to, emptied it says what it did.
        try other.edit(prompt, to: "")
        expectEqual(other.says(prompt), ["First", "edited"])
        other.answer(prompt, "Second")
        expectEqual(other.model.lastRequest?.messages.map(\.text), ["a", "First", "b"])
    },
    test("pasted into another file, a thread comes as far as each turn has the person's words, counted from the first, and never with a turn unanswered") {
        for (edited, turns, box) in [([1], [String](), "a"), ([0, 1], ["a", "b"], "c"), ([0, 2], ["a"], "b"), ([1, 2], [], "a")] {
            let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
            desk.answer(prompt, "One")
            desk.answer(prompt, to: "b", "Two")
            desk.answer(prompt, to: "c", "Three")
            for turn in edited { try desk.edit(prompt, turn: turn, to: "Mine \(turn)") }
            let other = try Desk(), record = try require(desk.editor.document[prompt])
            other.editor.transact("Paste") { $0.insert(record) }
            other.settle()
            expectEqual([other.turns(prompt), [other.card(prompt).text.plainText()]], [turns, [box]], "edited \(edited)")
            expect(!other.buttons(prompt).contains { $0.contains("stopped") }, "\(other.buttons(prompt))")
            other.answer(prompt, "Anew")
            expectEqual(other.model.lastRequest?.messages.map(\.text), turns.enumerated().flatMap { [$0.element, "Mine \($0.offset)"] } + [box], "edited \(edited)")
        }
    },
    test("pasted into another file, a turn with one of its several runs written over comes with that one") {
        let desk = try Desk(), prompt = desk.h.prompt("Say it", at: CGPoint(x: 40, y: 40))
        desk.models(["claude-opus-5-6", "claude-sonnet-5-6"], on: prompt)
        desk.model.fallback = { request in .success(ModelResponse(text: request.model.id ?? "")) }
        desk.run(prompt)
        desk.over(prompt)
        try desk.press("Claude Sonnet 5.6, finished", on: prompt)
        try desk.edit(prompt, to: "Mine")
        let other = try Desk(), record = try require(desk.editor.document[prompt])
        other.editor.transact("Paste") { $0.insert(record) }
        other.settle()
        expectEqual([other.turns(prompt), other.says(prompt)], [["Say it"], ["Mine", "edited"]])
    },
    test("a page that pulls prompts has the edited words, and what undo, redo and Revert leave") {
        let model = ScriptedLanguageModel()
        let desk = try Desk(model: model, registry: try Registry(plugins: pullPlugins(Desk.plugins(model), model)))
        let prompt = desk.h.prompt("Ask", at: CGPoint(x: 600, y: 40))
        desk.answer(prompt, "Old words")
        let skill = desk.h.skill("examples", at: CGRect(x: 0, y: 0, width: 520, height: 500))
        let page = desk.h.file("examples.md", "# T\n\n<!--pull:a1-->\n", in: skill, at: CGPoint(x: 24, y: 40))
        desk.editor.transact { $0.update(page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText("{prompt-card}"))]) } }
        desk.editor.undoHistory.seal()
        @MainActor func expectPulled(_ words: String, file: StaticString = #fileID, line: UInt = #line) {
            desk.settle()
            desk.h.wait(1000)
            expectEqual([desk.board.answer(to: "a1", on: page)?.lines.map(\.text), desk.editor.file[PulledLinesProperty.self]["a1", on: page]?.map(\.text)], [[words], [words]], file: file, line: line)
        }
        expectPulled("Old words")
        try desk.edit(prompt, to: "New words")
        expectPulled("New words")
        desk.editor.undo()
        expectPulled("Old words")
        desk.editor.redo()
        expectPulled("New words")
        desk.editor.selection = prompt
        try desk.menu(over: "Claude: ", of: prompt).choose("Revert to Original")
        expectPulled("Old words")
    },
    test("in the open answer ⌘A takes what's typed in, a copy is its source, what's cut or pasted is typed, and its menu is a text's") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "Keep **the** zoom")
        let reading = try desk.open(prompt), text = try require(reading.first as? PageTextView)
        text.selectAll(nil)
        expectEqual(text.selectedRange(), NSRange(location: 0, length: 17))
        // What ⌘C and ⌘X write, to a pasteboard of the test's: theirs is the person's.
        expect(text.writeSelection(to: pasteboard, types: [.string]))
        expectEqual(pasteboard.string(forType: .string), "Keep **the** zoom")
        text.delete(nil)
        expectEqual([reading.first.string, desk.latest(prompt)], ["", "Keep **the** zoom"])
        expect(text.readSelection(from: pasteboard, type: .string))
        text.setSelectedRange(NSRange(location: 0, length: 5))
        text.delete(nil)
        expectEqual(desk.latest(prompt), "**the** zoom")
        let menu = try require(text.menu(for: try require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                                             windowNumber: reading.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))))
        let actions = menu.items.compactMap(\.action).map(NSStringFromSelector)
        for action in ["cut:", "copy:", "paste:"] { expect(actions.contains(action), "\(actions)") }
        reading.leave()
        // Read only, a locked card's takes nothing.
        desk.editor.transact { $0.update(prompt) { $0[Frozen.self] = true } }
        let locked = try desk.open(prompt), read = try require(locked.first as? PageTextView)
        read.selectAll(nil)
        read.delete(nil)
        expect(!read.readSelection(from: pasteboard, type: .string))
        expectEqual([read.string, desk.latest(prompt)], ["**the** zoom", "**the** zoom"])
    },
    test("one word spelled two ways is an edit, and a mark of a page's (front matter, a pull, a pill's name) is only words in it") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "caf\u{E9}")
        try desk.edit(prompt, to: "cafe\u{301}")
        expect(desk.latest(prompt)?.utf8.elementsEqual("cafe\u{301}".utf8) == true)
        let words = "---\nname: x\n---\n<!--pull:a--> [b](b.md) {{c}} @d =e"
        let reading = try desk.open(prompt)
        reading.retype("")
        reading.type(words)
        expectEqual([reading.first.string, desk.latest(prompt)], [words, words])
        expectEqual(reading.texts.count, 1)
        reading.leave()
    },
])

/// A prompt answered twice, the first by Before and Now where `parted`, open on its page.
@MainActor private struct Opened {
    let desk: Desk, w: Window, prompt: ShapeID

    init(_ first: String = "One of them\n\n## Why\n\nIt is `so`", pasteboard: NSPasteboard? = nil) throws {
        desk = try Desk(pasteboard: pasteboard)
        prompt = desk.h.prompt("a", at: CGPoint(x: 100, y: 100))
        desk.answer(prompt, first)
        desk.answer(prompt, to: "b", "Two")
        desk.editor.undoHistory.seal()
        w = Window(desk.editor)
        w.open(prompt)
    }

    /// The words of an answer as they're read.
    func read(_ start: String) throws -> NSTextView {
        try require(w.all(NSTextView.self).first { $0.accessibilityLabel()?.hasPrefix("Claude") == true && $0.string.hasPrefix(start) && !$0.isHiddenOrHasHiddenAncestor }, "\(w.texts)")
    }

    func event(_ type: NSEvent.EventType, in view: NSView, at point: CGPoint, clicks: Int = 1) throws -> NSEvent {
        try require(NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: w.window.windowNumber, context: nil,
                                       eventNumber: 0, clickCount: clicks, pressure: 1))
    }

    /// A click on some words of a text.
    func click(on words: String, of text: NSTextView, clicks: Int = 1) throws {
        let range = (text.string as NSString).range(of: words)
        let rect = text.convert(w.window.convertFromScreen(text.firstRect(forCharacterRange: range, actualRange: nil)), from: nil), point = CGPoint(x: rect.minX + 1, y: rect.midY)
        NSApp.postEvent(try event(.leftMouseUp, in: text, at: point, clicks: clicks), atStart: true)
        text.mouseDown(with: try event(.leftMouseDown, in: text, at: point, clicks: clicks))
        w.window.settle()
    }

    func enter(_ text: NSTextView) { w.window.makeFirstResponder(text) }
    func typed() throws -> NSTextView {
        let typing = try require(w.typing, "\(String(describing: w.window.firstResponder))")
        expect(typing.isEditable, "“\(typing.string)” is typed in")
        return typing
    }
    func menu(_ text: NSTextView) throws -> NSMenu { try require(text.menu(for: event(.rightMouseDown, in: text, at: .zero))) }
    func titles(_ text: NSTextView) throws -> [String] { try menu(text).items.map { $0.isSeparatorItem ? "-" : $0.title } }
}

@MainActor let pageAnswerTests = Suite("Typing in an answer on its page", [
    test("what a longer answer typed there takes of the board is in the typing's step, and a shorter one pulls nothing up") {
        let long = (1...14).map { "Line \($0)" }.joined(separator: "\n\n")
        for (first, typed, isLonger) in [("Short.", long, true), (long, "Short.", false)] {
            let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 100, y: 100)), editor = desk.editor
            desk.answer(prompt, first)
            desk.h.wait(400)
            @MainActor func foot() -> CGFloat { editor.shapeContext.frame(of: prompt)!.maxY }
            let under = desk.h.memo("Under", "Under it", at: CGPoint(x: 120, y: foot() + 62))
            desk.h.wait(1)
            editor.undoHistory.seal()
            @MainActor func top() -> CGFloat { editor.shapeContext.frame(of: under)!.minY }
            let was = top(), tall = foot(), w = Window(editor)
            w.open(prompt)
            let read = try require(w.all(NSTextView.self).first { $0.accessibilityLabel()?.hasPrefix("Claude") == true && !$0.isHiddenOrHasHiddenAncestor })
            w.window.makeFirstResponder(read)
            w.press(Chord(.return))
            let typing = try require(w.typing)
            typing.selectAll(nil)
            typing.insertText(typed, replacementRange: NSRange(location: NSNotFound, length: 0))
            w.press(Chord(Key.escape))
            desk.h.wait(1000)
            let moved = top()
            if isLonger {
                expect(foot() > tall + 100 && moved >= foot() + 62 - 0.5, "\(moved) \(foot())")
            } else {
                expect(foot() < tall - 100 && moved == was, "\(moved) \(was) \(foot())")
            }
            editor.undo()
            desk.h.wait(1000)
            expectEqual([top(), foot()], [was, tall], "longer: \(isLonger)")
            editor.redo()
            desk.h.wait(1000)
            expectEqual(top(), moved, "longer: \(isLonger)")
        }
    },
    test("clicked, the caret is where it was clicked and what's typed is the answer, one step; Escape has the keys on it as it reads") {
        let o = try Opened(), desk = o.desk, prompt = o.prompt
        try o.click(on: "of them", of: o.read("One"))
        let typing = try o.typed()
        expectEqual(typing.accessibilityLabel(), "Claude")
        expectEqual(typing.selectedRange(), NSRange(location: 4, length: 0))
        o.w.type("or two ")
        o.w.type("or three ")
        expectEqual([desk.now(prompt)[0], desk.came(prompt)[0]], ["One or two or three of them", "One of them"].map { $0 + "\n\n## Why\n\nIt is `so`" })
        expect(o.w.says.contains { $0.hasPrefix("Claude: finished edited ") }, "\(o.w.says)")
        o.w.press(Chord(Key.escape))
        expect(o.w.typing === (try o.read("One or two or three")), "\(String(describing: o.w.window.firstResponder))")
        expectEqual(o.w.typing?.isEditable, false)
        expectEqual(desk.editor.page, prompt)
        expectEqual(desk.editor.undoHistory.undoName, "Edit Answer")
        desk.editor.undo()
        o.w.window.settle()
        _ = try o.read("One of them")
        expect(o.w.says.allSatisfy { !$0.contains("edited") }, "\(o.w.says)")
        desk.editor.redo()
        expectEqual(desk.model.requests.count, 2, "typing asks nothing")
    },
    test("what typing there pushes under the card goes back as far as an earlier turn's fold makes the card shorter") {
        for ends in [true, false] {
            let o = try Opened(), desk = o.desk, prompt = o.prompt, editor = desk.editor
            desk.h.wait(400)
            @MainActor func foot() -> CGFloat { editor.shapeContext.frame(of: prompt)!.maxY }
            let under = desk.h.memo("Under", "Under it", at: CGPoint(x: editor.shapeContext.frame(of: prompt)!.minX + 20, y: foot() + 62))
            desk.h.wait(1)
            editor.undoHistory.clear()
            @MainActor func top() -> CGFloat { editor.shapeContext.frame(of: under)!.minY }
            let was = top()
            o.enter(try o.read("Two"))
            o.w.press(Chord(.return))
            for line in 1...30 { o.w.type("\nline \(line)") }
            expectEqual(desk.words(prompt).folds.count, 1)
            expect(top() > foot() + 62, "\(top()) \(foot())")
            if !ends { editor.undoHistory.seal() }
            o.w.press(Chord(Key.escape))
            desk.h.wait(1000)
            expectEqual(top(), max(was, foot() + 62))
            editor.undo()
            desk.h.wait(1000)
            expectEqual(top(), was)
            expect(!editor.canUndo)
        }
    },
    test("walked to with Tab, Return types in it from its end, Tab goes on to what follows, and ⇧Tab back to it") {
        let o = try Opened()
        o.w.contents?.focus(nil)
        for _ in 0..<12 where (o.w.typing?.string.hasPrefix("One") != true) { o.w.press(Chord(.tab)) }
        o.w.press(Chord(.return))
        let typing = try o.typed()
        expectEqual(typing.selectedRange().location, (typing.string as NSString).length)
        o.w.type("!")
        o.w.press(Chord(.tab))
        expect(o.w.typing?.string == "b", "\(String(describing: o.w.window.firstResponder))")
        o.w.press(.backTab)
        expect(o.w.typing === (try o.read("One")))
        expect(o.w.typing?.string.hasSuffix("`so`!") == true && o.w.typing?.isEditable == false)
        // Left for something else on the page, its step closes, so the next is one of its own.
        o.w.press(Chord(.return))
        o.w.type("?")
        o.enter(try o.read("Two"))
        o.w.window.settle()
        expect(try o.read("One").string.hasSuffix("`so`!?"))
        o.desk.editor.undo()
        o.w.window.settle()
        expect(try o.read("One").string.hasSuffix("`so`!"))
    },
    test("⌘⏎ in it asks its turn again, its edit going to Before, where it's typed in too; emptied, it says what came") {
        let o = try Opened(), desk = o.desk, prompt = o.prompt
        o.enter(try o.read("Two"))
        o.w.press(Chord(.return))
        o.w.type(" of mine")
        desk.model.queue("Three")
        o.w.press(Chord(.return, .command))
        desk.until { desk.latest(prompt) == "Three" && desk.board.standing(of: prompt) == .finished }
        o.w.window.settle()
        expectEqual(desk.model.lastRequest?.messages.map(\.text), ["a", "One of them\n\n## Why\n\nIt is `so`", "b"])
        try o.click(on: "Two", of: o.read("Two of mine"), clicks: 2)
        expectEqual(try o.typed().selectedRange(), NSRange(location: 0, length: 3))
        o.w.type("Some")
        expectEqual(desk.card(prompt).before?.turns.last?.edited.map(\.text), ["Some of mine"])
        expectEqual(desk.latest(prompt), "Three")
        try o.typed().selectAll(nil)
        try o.typed().deleteBackward(nil)
        o.w.press(Chord(Key.escape))
        expectEqual(try o.read("Two").string, "Two")
        expectEqual(desk.card(prompt).before?.turns.last?.edited, [])
    },
    test("Revert to Original is in the menu of both halves where there's an edit, as on the card") {
        let o = try Opened(), desk = o.desk, prompt = o.prompt
        expect(try !o.titles(o.read("Two")).contains("Revert to Original"))
        o.enter(try o.read("Two"))
        o.w.press(Chord(.return))
        o.w.type(" of mine")
        o.w.press(Chord(Key.escape))
        let yours = try require(o.w.all(NSTextView.self).first { $0.accessibilityLabel() == "You" && $0.string == "b" })
        for half in [yours, try o.read("Two of mine")] { expectEqual(try o.titles(half).prefix(5), ["Run Again", "Edit", "Revert to Original", "Continue on New Card", "-"]) }
        try o.menu(o.read("Two of mine")).choose("Revert to Original")
        o.w.window.settle()
        expectEqual([try o.read("Two").string, desk.latest(prompt)], ["Two", "Two"])
        expectEqual(desk.editor.undoHistory.undoName, "Revert to Original")
        desk.editor.undo()
        expectEqual(desk.latest(prompt), "Two of mine")
        desk.editor.transact { $0.update(prompt) { $0[Frozen.self] = true } }
        o.w.window.settle()
        expect(try !o.titles(o.read("Two of mine")).contains("Revert to Original"))
    },
    test("one still coming is only read there, its words not lost to what's typed, and it's typed in once it has all come") {
        let o = try Opened(), desk = o.desk, prompt = o.prompt
        desk.write("c", on: prompt)
        desk.model.queue(script: [.text("Three"), .hold, .text(" more"), .end(.endTurn)])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        desk.until { o.w.texts.contains { $0.hasPrefix("Three") } }
        o.enter(try o.read("Three"))
        o.w.press(Chord(.return))
        expectEqual(o.w.typing?.isEditable, false)
        desk.model.release()
        desk.over(prompt)
        o.w.window.settle()
        o.enter(try o.read("Three more"))
        o.w.press(Chord(.return))
        o.w.type("!")
        expectEqual(desk.latest(prompt), "Three more!")
        // Locked as it's typed in, it's read again, and what was typed stays.
        desk.editor.transact { $0.update(prompt) { $0[Frozen.self] = true } }
        o.w.window.settle()
        let now = try o.read("Three more!")
        expect(!now.isEditable && now.isSelectable)
        try o.click(on: "more", of: now, clicks: 2)
        expectEqual(now.selectedRange(), NSRange(location: 6, length: 4), "selected, and so copied")
        o.w.press(Chord(.return))
        expect(o.w.typing?.isEditable != true)
    },
    test("its run undone while it's typed in, the typing is over, and Redo has the words back") {
        let o = try Opened(), desk = o.desk, prompt = o.prompt
        o.enter(try o.read("Two"))
        o.w.press(Chord(.return))
        o.w.type("!")
        // Undo past the typing takes the run.
        for _ in 0..<6 where desk.card(prompt).turns.count == 2 { desk.editor.undo() }
        expectEqual(desk.card(prompt).turns.count, 1)
        o.w.window.settle()
        expect(!o.w.texts.contains { $0.hasPrefix("Two") }, "\(o.w.texts)")
        expect(o.w.typing?.isEditable != true)
        while desk.editor.undoHistory.canRedo { desk.editor.redo() }
        o.w.window.settle()
        expectEqual(try o.read("Two").string, "Two!")
    },
    test("typing in it moves no word of the page") {
        let words = "# Keep the zoom\n\nA board used to open at 100% wherever you had left it. It now opens at the zoom you closed it at.\n\n- one `camera`\n- two, as `let zoom = the zoom that was there as the board was closed, or 100% where it was never opened`\n\n```\nlet x = 1\n```\nend"
        let o = try Opened(words)
        o.w.window.appearance = NSAppearance(named: .aqua)
        o.enter(try require(o.w.all(NSTextView.self).first { $0.accessibilityLabel() == "You" }))
        @MainActor func drawn() throws -> NSBitmapImageRep {
            let view = try require(o.w.window.contentView), rep = try require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            return rep
        }
        let text = try o.read("# Keep"), box = text.convert(text.bounds, to: nil), reading = try drawn()
        o.enter(text)
        o.w.press(Chord(.return))
        let typing = try o.typed()
        expectEqual(typing.convert(typing.bounds, to: nil).minY.rounded(), box.minY.rounded())
        o.w.window.makeFirstResponder(nil)
        let open = try drawn(), scale = CGFloat(open.pixelsWide) / o.w.window.contentView!.bounds.width
        var ink = 0, off = 0
        for y in Int((o.w.window.contentView!.bounds.height - box.maxY + 4) * scale)..<Int((o.w.window.contentView!.bounds.height - box.minY - 4) * scale) {
            for x in Int((box.minX + 4) * scale)..<Int((box.maxX - 4) * scale) {
                let (a, b) = (reading.colorAt(x: x, y: y), open.colorAt(x: x, y: y))
                guard let a, let b else { continue }
                if a.brightnessComponent < 0.5 { ink += 1 }
                if abs(a.brightnessComponent - b.brightnessComponent) > 0.02 { off += 1 }
            }
        }
        expect(ink > 300 && off == 0, "\(ink) of ink, \(off) not as they were")
    },
])
