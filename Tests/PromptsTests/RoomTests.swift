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

/// A prompt with a card under it, `gap` away.
@MainActor private struct Stack {
    let desk: Desk, prompt: ShapeID, under: ShapeID
    var editor: CanvasEditor { desk.editor }

    init(_ words: MentionText = "Write it", gap: CGFloat = 60, on desk: Desk? = nil) throws {
        self.desk = try desk ?? Desk()
        prompt = self.desk.h.prompt(words, at: CGPoint(x: 100, y: 100))
        let foot = self.desk.editor.shapeContext.frame(of: prompt)!.maxY
        under = self.desk.h.memo("Under", "Under it", at: CGPoint(x: 120, y: foot + gap))
        self.desk.h.wait(1)
        editor.undoHistory.seal()
    }

    /// How far the card under it is from its foot.
    var gap: CGFloat { top - editor.shapeContext.frame(of: prompt)!.maxY }
    var top: CGFloat { editor.shapeContext.frame(of: under)!.minY }
    var tall: CGFloat { editor.shapeContext.frame(of: prompt)!.height }
    var clear: CGFloat { 54 }

    /// Lets the words that wait come, once there are some.
    func release(file: StaticString = #fileID, line: UInt = #line) {
        spinRunLoop(until: { desk.model.waiting > 0 }, timeout: 5, file: file, line: line)
        desk.model.release()
    }

    /// Lets time pass until what has come says `words`, and then as long as room waits.
    func comes(_ words: String, file: StaticString = #fileID, line: UInt = #line) {
        for _ in 0..<100 where desk.runsOf(prompt).first?.text.contains(words) != true {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.005))
            desk.h.wait(50)
        }
        expect(desk.runsOf(prompt).first?.text.contains(words) == true, "\(desk.runsOf(prompt))", file: file, line: line)
        desk.h.wait(300)
    }
}

private let long = (1...12).map { "Line \($0) of the answer." }.joined(separator: "\n\n")

@MainActor let roomTests = Suite("Room under a prompt", [
    test("an answer moves what's below down as it comes, clear of its title, and one Undo puts it all back") {
        let stack = try Stack(), desk = stack.desk, was = stack.top
        desk.model.queue(script: [.text(long), .hold, .text("\n\nThe end."), .end(.endTurn)])
        desk.run(stack.prompt)
        stack.comes("12")
        let written = stack.top
        expect(written > was && stack.gap >= stack.clear, "while it's still coming: \(stack.gap)")
        stack.release()
        desk.over(stack.prompt)
        desk.h.wait(300)
        expect(stack.top > written && stack.gap >= stack.clear, "and at its end: \(stack.gap)")
        expectEqual(stack.editor.undoHistory.undoName, "Run")
        stack.editor.undo()
        expectEqual(stack.top, was)
        expectEqual(desk.turns(stack.prompt), [])
        desk.h.wait(1000)
        expectEqual(stack.top, was, "what was undone stays so")
        stack.editor.redo()
        desk.h.wait(1000)
        expect(stack.gap >= stack.clear, "with its room: \(stack.gap)")
        expect(!stack.editor.canRedo)
    },
    test("room is made a few times a second at most while words come") {
        let stack = try Stack(gap: 54), desk = stack.desk
        desk.model.queue(script: (1...20).flatMap { [.text("Line \($0).\n\n"), .hold] } + [.end(.endTurn)])
        desk.run(stack.prompt)
        stack.comes("Line 1.")
        var tops: Set<CGFloat> = [], grown: Set<CGFloat> = []
        for line in 2...20 {
            // Once it waits again its words have been heard.
            stack.release()
            spinRunLoop(until: { desk.model.waiting > 0 }, timeout: 5)
            desk.h.wait(50)
            expect(desk.runsOf(stack.prompt).first?.text.contains("Line \(line).") == true)
            tops.insert(stack.top)
            grown.insert(stack.tall)
        }
        expect(grown.count > 10, "\(grown.count)")
        expect(tops.count >= 3 && tops.count <= 6, "in a second: \(tops.count)")
        desk.end([stack.prompt])
    },
    test("a reply makes its room in its own step") {
        let stack = try Stack(), desk = stack.desk
        desk.answer(stack.prompt, "Short.")
        desk.h.wait(300)
        desk.write("Longer", on: stack.prompt)
        stack.editor.undoHistory.seal()
        let was = stack.top
        desk.answer(stack.prompt, long)
        desk.h.wait(300)
        expect(stack.gap >= stack.clear, "\(stack.gap)")
        expectEqual(stack.editor.undoHistory.undoName, "Reply")
        stack.editor.undo()
        expectEqual(stack.top, was)
        expectEqual(desk.turns(stack.prompt), ["Write it"])
    },
    test("nudges made as an answer comes stay one step, under which the room is the run's: undoing them leaves it") {
        let stack = try Stack(), desk = stack.desk, other = desk.h.memo("Away", at: CGPoint(x: 700, y: 0))
        desk.model.queue(script: [.text("One."), .hold, .text("\n\n" + long), .hold, .text("\n\n" + long), .end(.endTurn)])
        desk.run(stack.prompt)
        stack.comes("One.")
        let started = stack.top
        @MainActor func nudge(_ x: CGFloat) { stack.editor.transact("Nudge", coalescing: "nudge") { $0.update(other, as: Memo.self) { $0.props.frame.origin.x = x } } }
        nudge(710)
        stack.release()
        stack.comes("12")
        let grown = stack.top
        expect(grown > started && stack.gap >= stack.clear)
        nudge(720)
        stack.editor.undo()
        expectEqual(stack.editor.document[other]?.box?.minX, 700)
        expectEqual(stack.top, grown)
        expectEqual(desk.turns(stack.prompt), ["Write it"])
        desk.end([stack.prompt])
    },
    test("after a save the room of what comes is one step, however much comes") {
        let stack = try Stack(), desk = stack.desk
        desk.model.queue(script: [.text("One."), .hold, .text("\n\n" + long), .hold, .text("\n\n" + long), .end(.endTurn)])
        desk.run(stack.prompt)
        stack.comes("One.")
        let saved = stack.top
        stack.editor.undoHistory.breakStep()
        stack.release()
        stack.comes("12")
        stack.release()
        desk.over(stack.prompt)
        desk.h.wait(300)
        expect(stack.gap >= stack.clear, "\(stack.gap)")
        expectEqual(stack.editor.undoHistory.undoName, "Make Room")
        stack.editor.undo()
        expectEqual(stack.top, saved)
        expectEqual(stack.editor.undoHistory.undoName, "Run")
    },
    test("turned over, unfolded and opened, a card makes room in the step of the press, which Undo turns back") {
        let stack = try Stack(gap: 54), desk = stack.desk, skill = desk.h.skill("a", at: CGRect(x: 600, y: 0, width: 300, height: 400))
        for index in 0..<8 { desk.h.file(index == 0 ? "SKILL.md" : "file-\(index).md", "Words", in: skill, at: CGPoint(x: 610, y: 40 + 40 * CGFloat(index))) }
        desk.join(stack.prompt, to: skill)
        desk.h.wait(300)
        stack.editor.undoHistory.seal()
        let was = stack.top, front = stack.tall
        desk.runs.turn(stack.prompt)
        expect(stack.tall > front)
        expect(stack.gap >= stack.clear, "\(stack.gap)")
        expectEqual(stack.editor.undoHistory.undoName, "Turn Over")
        let turned = stack.top
        desk.runs.turn(stack.prompt)
        expectEqual(stack.top, turned, "nothing is pulled back up")
        desk.runs.turn(stack.prompt)
        expectEqual(stack.top, turned, "nor pushed twice")
        stack.editor.undo()
        expect(!desk.board.look(of: stack.prompt).isTurned)
        expectEqual(stack.top, was)
        stack.editor.redo()
        expect(desk.board.look(of: stack.prompt).isTurned)
        expectEqual(stack.top, turned)
    },
    test("a look that made no room is no step's: undoing one from before it leaves the card as it's looked at") {
        let stack = try Stack(gap: 900), desk = stack.desk
        desk.answer(stack.prompt, "Short.")
        desk.h.wait(300)
        desk.runs.turn(stack.prompt)
        desk.runs.turn(stack.prompt)
        stack.editor.undoHistory.seal()
        let spare = desk.h.memo("Spare", "x", at: CGPoint(x: 2000, y: 0))
        desk.runs.turn(stack.prompt)
        expect(desk.board.look(of: stack.prompt).isTurned)
        stack.editor.undo()
        expectEqual(stack.editor.document[spare], nil)
        expect(desk.board.look(of: stack.prompt).isTurned)
    },
    test("a sent turn opened to be asked anew makes room for its rows") {
        let stack = try Stack("Say {{what}}", gap: 54), desk = stack.desk, note = desk.h.memo("Hello", "Greeting", at: CGPoint(x: 700, y: 0))
        desk.fill(stack.prompt, "what", with: [(note, "Greeting")])
        desk.answer(stack.prompt, "Short.")
        desk.h.wait(300)
        stack.editor.undoHistory.seal()
        let was = stack.top, front = stack.tall
        try desk.press("You: Say Hello", on: stack.prompt)
        _ = stack.editor.makeEditingView()
        expect(stack.tall > front)
        expect(stack.gap >= stack.clear, "\(stack.gap)")
        stack.editor.endEditing()
        stack.editor.undo()
        expectEqual(stack.top, was)
    },
    test("an answer that comes while another board is shown has its room as its own is again") {
        let stack = try Stack(), desk = stack.desk, pocket = desk.h.add(Pocket(CGRect(x: 700, y: 0, width: 200, height: 100)))
        desk.h.wait(1)
        desk.model.queue(script: [.hold, .text(long), .end(.endTurn)])
        desk.run(stack.prompt)
        desk.until { !desk.runsOf(stack.prompt).isEmpty }
        expect(desk.h.enter(pocket))
        stack.release()
        desk.over(stack.prompt)
        expect(stack.editor.showBoard(.root))
        desk.h.wait(300)
        expect(stack.gap >= stack.clear, "\(stack.gap)")
    },
    test("a card put down under a prompt, or beside a skill, is clear of what's there with its title") {
        let desk = try Desk(), prompt = desk.h.prompt("Write it", at: CGPoint(x: 100, y: 100))
        desk.answer(prompt, "Short.")
        let foot = desk.editor.shapeContext.frame(of: prompt)!.maxY
        let under = desk.h.memo("Under", "Under it", at: CGPoint(x: 120, y: foot + 40))
        desk.editor.selection = prompt
        expect(desk.editor.focusPart(try require(desk.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("Claude: ") }).id, of: prompt))
        desk.editor.perform("continueFromTurn", on: [prompt])
        let made = try require(desk.editor.document.shapes.last { $0.kind == PromptCard.kind && $0.id != prompt })
        expect(desk.editor.shapeContext.frame(of: made)!.minY - desk.editor.shapeContext.frame(of: under)!.maxY >= 54)
    },
])
