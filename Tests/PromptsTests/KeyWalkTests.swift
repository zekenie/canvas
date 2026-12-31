import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import Foundation
import FullPage
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit

// What the kit draws and puts up, walked with keys (docs/topics/keyboard-navigation.md).

/// The walk of a window: what's selected, the part of it that's focused, else whatever AppKit has the keys on, by what VoiceOver calls it.
@MainActor
private func walk(_ w: Window) -> KeyWalk {
    let editor = w.editor
    return KeyWalk(w.window, editor: editor, readers: [.canvas(w.all(CanvasView.self)[0], selection: { [editor] in editor.selectedShapeIDs.map { _ in "card" } },
                                                              part: { [editor] in editor.focusedPart?.title })])
}

/// ⌥Tab to the part of the selected card that says `title`.
@MainActor
private func go(_ w: Window, _ walk: KeyWalk, _ title: String, file: StaticString = #fileID, line: UInt = #line) {
    for _ in 0..<40 where w.editor.focusedPart?.title != title { walk.press(.optionTab) }
    expectEqual(w.editor.focusedPart?.title, title, walk.traceText, file: file, line: line)
}

/// Where the keys are, as VoiceOver has it.
@MainActor
private func keys(_ w: Window) -> String {
    let view = w.window.firstResponder as? NSView
    if view is CanvasView, let title = w.editor.focusedPart?.title { return title }
    return view?.accessibilityLabel() ?? ""
}

@MainActor let promptKeyWalkTests = Suite("prompt key walks", [
    test("a prompt's words and rows: Return to type, Tab on to the rows, ⇧Tab back into the words, Escape out") {
        let h = try promptHarness()
        _ = h.memo("before", "Before", at: CGPoint(x: 100, y: 0))
        let prompt = h.prompt("Say {{a}}.", at: CGPoint(x: 100, y: 200))
        let w = Window(h.editor)
        h.editor.selection = prompt; w.window.settle()
        let walk = walk(w)
        walk.press(Chord(.return))
        expectEqual(h.editor.editingShapeID, prompt)
        walk.press(Chord(.tab))
        expectEqual(h.editor.editingShapeID, nil)
        let first = try require(h.editor.focusedPart?.title)
        walk.press(Chord(.tab))
        let second = try require(h.editor.focusedPart?.title)
        expect(first != second, walk.traceText)
        walk.press(.backTab)
        expectEqual(h.editor.focusedPart?.title, first, walk.traceText)
        walk.press(.backTab)
        expectEqual(h.editor.editingShapeID, prompt, "⇧Tab before the first row is the words: \(walk.traceText)")
        walk.press(.backTab)
        expectEqual(h.editor.editingShapeID, nil)
        expectEqual(h.editor.selection, prompt, "⇧Tab out of the words is the card, as Escape: \(walk.traceText)")
        expectEqual(h.editor.focusedPart?.title, nil)
    },
    test("a talk by keys alone: asked, replied to, walked turn by turn in order and back, an earlier turn asked anew, and one deleted") {
        let desk = try Desk(), h = desk.h, prompt = h.prompt("", at: CGPoint(x: 100, y: 100))
        let w = Window(h.editor)
        h.editor.selection = prompt; w.window.settle()
        let walk = walk(w)
        @MainActor func says(_ answer: String, after chords: [Chord]) {
            desk.model.queue(answer)
            chords.forEach { walk.press($0) }
            desk.until { desk.latest(prompt) == answer && desk.board.standing(of: prompt) == .finished }
        }
        @MainActor func go(_ title: String) {
            for _ in 0..<30 where h.editor.focusedPart?.title != title { walk.press(.optionTab) }
            expectEqual(h.editor.focusedPart?.title, title, walk.traceText)
        }
        walk.press(Chord(.return))
        "Write it".forEach { walk.press(Chord($0)) }
        says("First", after: [Chord(.return, .command)])
        expectEqual([h.editor.editingShapeID, h.editor.selection], [nil, prompt], "Return is the reply: \(walk.traceText)")
        walk.press(Chord(.return))
        "Shorter".forEach { walk.press(Chord($0)) }
        says("Second", after: [Chord(.return, .command)])

        // Through the turns, first to last, and the same way back.
        var there: [String] = []
        repeat { walk.press(.optionTab); there.append(h.editor.focusedPart?.title ?? "") } while !(there.last ?? "").hasPrefix("Claude: Second") && there.count < 30
        let turns = there.filter { $0.hasPrefix("You: ") || $0.hasPrefix("Claude: ") }
        expectEqual(turns, ["You: Write it", "Claude: First", "You: Shorter", "Claude: Second"], walk.traceText)
        var back = [there.last ?? ""]
        while back.count < there.count { walk.press(.optionBackTab); back.append(h.editor.focusedPart?.title ?? "") }
        expectEqual(back.reversed(), there, walk.traceText)

        // The first asked in other words, and what followed goes with it.
        go("You: Write it")
        walk.press(Chord(.return))
        expectEqual(h.editor.editingShapeID, prompt)
        " well".forEach { walk.press(Chord($0)) }
        says("Third", after: [Chord(.return, .command)])
        expectEqual(desk.turns(prompt), ["Write it well"], walk.traceText)
        go("You: Write it well")
        walk.press(Chord(.delete))
        expectEqual(desk.turns(prompt), ["Write it", "Shorter"], "the new try goes, and what was before it is the talk: \(walk.traceText)")
        go("You: Write it")
        walk.press(Chord(.delete))
        expectEqual(desk.turns(prompt), [], walk.traceText)
        expect(h.editor.document[prompt] != nil, "the turn, not the card")
        desk.end([prompt])
    },
    test("what's changed, Before and Now, and a turn taken to a new card, by keys alone and back") {
        let desk = try Desk(), h = desk.h, it = h.skill(saying: "Say why.\n"), prompt = h.prompt("Write it", at: CGPoint(x: 700, y: 100))
        desk.join(prompt, to: it.skill)
        desk.answer(prompt, "First")
        h.write(it.main, "Say why.\nBriefly.\n")
        let w = Window(h.editor)
        h.editor.selection = prompt; w.window.settle()
        let walk = walk(w)
        @MainActor func go(_ title: String) {
            for _ in 0..<30 where h.editor.focusedPart?.title != title { walk.press(.optionTab) }
            expectEqual(h.editor.focusedPart?.title, title, walk.traceText)
        }
        // To the line under the answer, and there the page's new lines are marked.
        go("changed SKILL.md, 1 added")
        walk.press(Chord(.return))
        expectEqual(desk.board.newLines(of: it.main), [1], walk.traceText)
        expectEqual(h.editor.selection, prompt)
        go("Run Again")
        desk.model.queue("Second")
        walk.press(Chord(.return))
        desk.until { desk.latest(prompt) == "Second" && desk.board.standing(of: prompt) == .finished }
        go("Before")
        walk.press(Chord(.return))
        expect(desk.board.look(of: prompt).showsBefore, walk.traceText)
        go("Claude: First, from before your change")
        // Back the way it came: what was loaded, then the side that was chosen over.
        for title in ["loaded commit-message, 3", "Now"] {
            walk.press(.optionBackTab)
            expectEqual(h.editor.focusedPart?.title, title, walk.traceText)
        }
        walk.press(Chord(.return))
        expect(!desk.board.look(of: prompt).showsBefore, walk.traceText)
        go("Claude: Second")
        walk.press(Chord(.return, .shift))
        let made = try require(h.editor.selection)
        expectEqual([desk.turns(made), desk.turns(prompt)], [["Write it"], ["Write it"]], walk.traceText)
        expect(made != prompt)
        desk.end([prompt, made])
    },
    test("an answered prompt's words are read with keys, and Tab, ⇧Tab and Escape each leave them") {
        let desk = try Desk(), h = desk.h
        let prompt = h.prompt("Say something.", at: CGPoint(x: 100, y: 100))
        desk.model.queue("Intro.\n\nalpha words\n")
        desk.run(prompt)
        desk.until({ desk.board.standing(of: prompt) == .finished })
        let w = Window(h.editor)
        h.editor.selection = prompt; w.window.settle()
        let walk = walk(w)
        for chord in [Chord(.tab), .backTab, Chord(.escape)] {
            let answer = try require(h.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("Claude: ") })
            expect(h.editor.focusPart(answer.id, of: prompt))
            walk.press(Chord(.return))
            expectEqual(keys(w), "Answer", walk.traceText)
            walk.press(chord)
            expectEqual(h.editor.editingShapeID, nil, "\(chord) leaves the words: \(walk.traceText)")
            expectEqual(h.editor.selection, prompt)
        }
        desk.end([prompt])
    },
    test("a new skill: Tab from its name goes to the description, and from there nothing typed reaches the board") {
        let h = try promptHarness()
        let w = Window(h.editor)
        let walk = walk(w)
        walk.press(Chord("l"))
        walk.press(Chord(.return))
        for letter in "review" { walk.press(Chord(letter)) }
        walk.press(Chord(.tab))
        h.wait(1); w.window.settle()
        expectEqual(keys(w), "description", walk.traceText)
        for letter in "judges" { walk.press(Chord(letter)) }
        walk.press(Chord(.tab))
        let at = keys(w)
        for letter in "ll" { walk.press(Chord(letter)) }
        let skills = h.editor.document.shapes.filter { $0.kind == Skill.kind }
        expectEqual(skills.count, 1, "at \(at): \(walk.traceText)")
        let main = try require(skills.first.flatMap { SkillContents(of: $0.id, on: h.editor.document)?.main })
        let text = h.text(main.id)
        expect(text.contains("name: review") && text.contains("description: judges"), text)
    },
    test("a script's and a picture's full page: its one stop is named, and Tab, ⇧Tab, Escape and ⌘↑ each leave") {
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!
        for (name, bytes) in [("shot.png", png), ("check.py", Data("#!/usr/bin/env python3\nprint(1)\n".utf8))] {
            let h = try promptHarness(), it = h.skill("commit-message", saying: "# A\n")
            let id = h.asset(name, FileAsset(bytes: bytes, mode: 0o755), in: it.skill, at: CGPoint(x: 560, y: 40))
            let w = Window(h.editor)
            let walk = walk(w)
            for chord in [Chord(.tab), .backTab, Chord(.escape), Chord(.up, .command)] {
                h.editor.selection = id; w.window.settle()
                walk.press(Chord(.down, .command))
                expectEqual(h.editor.page, id, "\(name): \(walk.traceText)")
                expectEqual(keys(w), name, walk.traceText)
                walk.press(chord)
                expectEqual(h.editor.page, nil, "\(name): \(chord) leaves")
            }
        }
    },
    test("Escape out of a turn or an answer on a card has the keys back on the part it was opened from") {
        let desk = try Desk(), prompt = desk.h.prompt("Write it", at: CGPoint(x: 100, y: 100))
        desk.answer(prompt, "First")
        desk.answer(prompt, to: "Shorter", "Second")
        let w = Window(desk.editor)
        let walk = walk(w)
        for title in ["You: Shorter", "Claude: Second"] {
            desk.editor.selection = nil
            desk.editor.selection = prompt
            w.window.settle()
            go(w, walk, title)
            walk.press(Chord(.return))
            walk.press(Chord(.escape))
            expectEqual(desk.editor.focusedPart?.title, title, walk.traceText)
        }
    },
    test("⇧Tab from the row Tab left words for goes back into those words, an earlier turn's or the box's") {
        let desk = try Desk(), prompt = desk.h.prompt("Write it", at: CGPoint(x: 100, y: 100))
        desk.answer(prompt, "First")
        desk.answer(prompt, to: "Shorter", "Second")
        let w = Window(desk.editor)
        desk.editor.selection = prompt
        w.window.settle()
        let walk = walk(w)
        go(w, walk, "You: Write it")
        walk.press(Chord(.return))
        walk.press(Chord(.tab))
        walk.press(.backTab)
        expectEqual((w.window.firstResponder as? NSTextView)?.string, "Write it", walk.traceText)
        walk.press(Chord(.escape))
        expectEqual(desk.editor.focusedPart?.title, "You: Write it", walk.traceText)
        // The box's: before the first row, another turn's blank among them or not.
        let blanks = desk.h.prompt("Say {{it}}", at: CGPoint(x: 600, y: 100))
        let note = desk.h.memo("alpha", "Alpha", at: CGPoint(x: 0, y: 500))
        desk.fill(blanks, with: [(note, "Alpha")])
        desk.answer(blanks, "Said")
        desk.editor.selection = blanks
        w.window.settle()
        walk.press(Chord(.return))
        walk.press(Chord(.tab))
        walk.press(.backTab)
        expectEqual((w.window.firstResponder as? NSView)?.accessibilityLabel(), "Reply", walk.traceText)
    },
    test("⌘. with the keys in a card's words or on its answer stops the run, and leaves them and the card as they were") {
        let desk = try Desk(), prompt = desk.h.prompt("Write it", at: CGPoint(x: 100, y: 100))
        desk.answer(prompt, "First")
        let w = Window(desk.editor)
        let walk = walk(w)
        for title in ["You: Write it", "Claude: First"] {
            desk.editor.selection = nil
            desk.editor.selection = prompt
            w.window.settle()
            desk.model.queue(script: [.text("Start "), .hold, .text("end")])
            desk.write("Shorter", on: prompt)
            desk.run(prompt)
            desk.until { desk.board.standing(of: prompt) == .running }
            w.window.settle()
            go(w, walk, title)
            walk.press(Chord(.return))
            let held = w.window.firstResponder
            walk.press(Chord(".", .command))
            desk.until { desk.board.standing(of: prompt) != .running }
            w.window.settle()
            expectEqual(desk.board.standing(of: prompt), .stopped, "\(title): \(walk.traceText)")
            expectEqual(desk.editor.selection, prompt, walk.traceText)
            expect(desk.editor.editingShapeID == prompt && w.window.firstResponder === held, "\(title): the words are still open")
            walk.press(Chord(.escape))
            desk.model.release()
            desk.settle()
        }
    },
    test("one of two runs opened by Return keeps the keys on a part, and Escape goes back to them all, on the row it was opened from") {
        let desk = try Desk(), prompt = desk.h.prompt("Say {{it}}", at: CGPoint(x: 600, y: 100))
        let a = desk.h.memo("alpha", "Alpha", at: CGPoint(x: 0, y: 500)), b = desk.h.memo("beta", "Beta", at: CGPoint(x: 300, y: 500))
        desk.fill(prompt, with: [(a, "Alpha"), (b, "Beta")])
        desk.model.queue("one")
        desk.model.queue("two")
        desk.run(prompt)
        desk.until { desk.board.runs(of: prompt) == nil && !desk.kept(prompt).isEmpty }
        let w = Window(desk.editor)
        desk.editor.selection = prompt
        w.window.settle()
        let walk = walk(w)
        go(w, walk, "Alpha, finished")
        walk.press(Chord(.return))
        expectEqual(desk.editor.focusedPart?.title.hasSuffix("all runs"), true, walk.traceText)
        walk.press(Chord(.escape))
        expectEqual(desk.editor.selection, prompt, walk.traceText)
        expectEqual(desk.board.look(of: prompt).picked, nil, walk.traceText)
        expectEqual(desk.editor.focusedPart?.title, "Alpha, finished", walk.traceText)
        // And by the line itself.
        walk.press(Chord(.return))
        walk.press(Chord(.return))
        expectEqual(desk.editor.focusedPart?.title, "Alpha, finished", walk.traceText)
        walk.press(Chord(.escape))
        walk.press(Chord(.escape))
        expectEqual(desk.editor.selection, nil, walk.traceText)
    },
])
