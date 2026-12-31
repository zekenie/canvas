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

private struct Dice: RandomNumberGenerator {
    var seed: UInt64
    mutating func next() -> UInt64 {
        seed &+= 0x9E37_79B9_7F4A_7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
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
        expectEqual(stack.top, was, "turned back, what's below is where it was")
        expectEqual(stack.editor.undoHistory.undoName, "Turn Over")
        stack.editor.undo()
        expect(desk.board.look(of: stack.prompt).isTurned)
        expectEqual(stack.top, turned, "and undone, as it was turned over")
        stack.editor.redo()
        expectEqual(stack.top, was)
        desk.runs.turn(stack.prompt)
        expectEqual(stack.top, turned)
        stack.editor.undo()
        expect(!desk.board.look(of: stack.prompt).isTurned)
        expectEqual(stack.top, was)
        stack.editor.redo()
        expect(desk.board.look(of: stack.prompt).isTurned)
        expectEqual(stack.top, turned)
    },
    test("headings of an answer and folded turns opened and closed, in any order, leave what's below where it was") {
        let stack = try Stack(gap: 54), desk = stack.desk, prompt = stack.prompt
        // So long that the turn before it is a line whatever's open of it.
        let parts = (1...40).map { "## Part \($0)\n\n" + String(repeating: "a line of \($0)\n", count: 15) }.joined()
        desk.answer(prompt, long)
        desk.answer(prompt, to: "Again", parts)
        desk.h.wait(300)
        // Up in the room the first turn left as it became a line.
        stack.editor.transact { $0.update(stack.under) { $0.box?.origin.y -= stack.gap - stack.clear } }
        stack.editor.undoHistory.seal()
        /// A heading of the last answer.
        @MainActor func press(_ title: String) throws { try require(stack.editor.shapeParts(of: prompt).last { $0.title == title }, title).press(stack.editor) }
        let was = stack.top, first = desk.card(prompt).turns[0].id
        try press("Part 2, collapsed")
        expect(stack.top > was && stack.gap >= stack.clear, "\(stack.gap)")
        expectEqual(stack.editor.undoHistory.undoName, "Open")
        let two = stack.top
        try press("Part 4, collapsed")
        desk.board.look(at: prompt) { $0.unfolded.insert(first) }
        let all = stack.top
        expect(all > two + 400, "a turn that was a line is there whole: \(all), \(two)")
        try press("Part 2, expanded")
        expect(stack.top < all && stack.gap >= stack.clear)
        expectEqual(stack.editor.undoHistory.undoName, "Close")
        desk.board.look(at: prompt) { $0.unfolded = [] }
        try press("Part 4, expanded")
        expectEqual(stack.top, was)
        expectEqual(desk.board.look(of: prompt), ThreadLook(), "nothing of it is open")
        for _ in 0..<3 { stack.editor.undo() }
        expectEqual(stack.top, all)
        for _ in 0..<3 { stack.editor.undo() }
        expectEqual(stack.top, was)
        expect(desk.board.look(of: prompt).unfolded.isEmpty)
    },
    test("an answer that comes while something's open keeps its room as that's closed, and a shorter one pulls nothing up by itself") {
        let stack = try Stack(gap: 54), desk = stack.desk, prompt = stack.prompt
        let skill = desk.h.skill("a", at: CGRect(x: 600, y: 0, width: 300, height: 400))
        for index in 0..<8 { desk.h.file(index == 0 ? "SKILL.md" : "file-\(index).md", "Words", in: skill, at: CGPoint(x: 610, y: 40 + 40 * CGFloat(index))) }
        desk.join(prompt, to: skill)
        desk.answer(prompt, "Short.")
        desk.h.wait(300)
        let was = stack.top, gap = stack.gap
        desk.answer(prompt, to: "More", long)
        desk.h.wait(300)
        let grown = stack.top
        expect(grown > was)
        desk.runs.turn(prompt)
        desk.runs.turn(prompt)
        expectEqual(stack.top, grown)
        expectEqual(stack.gap, gap)
        // Asked again it's short: what's below stays, and the room that leaves is filled before anything moves.
        desk.answer(prompt, "Short.")
        desk.h.wait(300)
        expect(stack.gap >= gap)
        let calm = stack.top
        desk.runs.turn(prompt)
        desk.runs.turn(prompt)
        expectEqual(stack.top, calm)
        expect(stack.gap >= stack.clear)
    },
    test("what's put in the way while a card is turned over stays, and what goes back stops under it") {
        let stack = try Stack(gap: 54), desk = stack.desk, prompt = stack.prompt
        let skill = desk.h.skill("a", at: CGRect(x: 600, y: 0, width: 300, height: 400))
        for index in 0..<8 { desk.h.file(index == 0 ? "SKILL.md" : "file-\(index).md", "Words", in: skill, at: CGPoint(x: 610, y: 40 + 40 * CGFloat(index))) }
        desk.join(prompt, to: skill)
        desk.h.wait(300)
        let wide = stack.under
        stack.editor.transact { $0.update(wide, as: Memo.self) { $0.props.frame.size.width = 460 } }
        let was = stack.top
        desk.runs.turn(prompt)
        let put = desk.h.memo("Mine", "Put there", at: CGPoint(x: 480, y: was + 10))
        desk.runs.turn(prompt)
        expectEqual(stack.editor.document[put]?.box?.minY, was + 10)
        expect(stack.top >= was + 130, "\(stack.top)")
    },
    test("a file saved with a card turned over opens with it turned back, and what's below where it was, with nothing to undo") {
        let stack = try Stack(gap: 54), desk = stack.desk, prompt = stack.prompt
        let skill = desk.h.skill("a", at: CGRect(x: 600, y: 0, width: 300, height: 400))
        for index in 0..<8 { desk.h.file(index == 0 ? "SKILL.md" : "file-\(index).md", "Words", in: skill, at: CGPoint(x: 610, y: 40 + 40 * CGFloat(index))) }
        desk.join(prompt, to: skill)
        desk.h.wait(300)
        let was = stack.top
        desk.runs.turn(prompt)
        let turned = stack.top, codec = BoardCodec(registry: stack.editor.registry)
        let file = try codec.decode(codec.encode(stack.editor.file)).file
        let again = try EditorHarness(plugins: Desk.plugins(ScriptedLanguageModel()), file: file)
        again.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        again.wait(500)
        @MainActor func top() -> CGFloat? { again.editor.shapeContext.frame(of: stack.under)?.minY }
        expect(!again.editor.canUndo)
        again.editor.promptParts?.runs?.turn(prompt)
        expectEqual(top(), turned)
        again.editor.promptParts?.runs?.turn(prompt)
        expectEqual(top(), was)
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
    test("a sent turn opened, and left as it was, leaves what's below where it was and nothing to undo") {
        let stack = try Stack("Say {{what}}", gap: 54), desk = stack.desk, note = desk.h.memo("Hello", "Greeting", at: CGPoint(x: 700, y: 0))
        desk.fill(stack.prompt, "what", with: [(note, "Greeting")])
        desk.answer(stack.prompt, "Short.")
        desk.h.wait(300)
        stack.editor.undoHistory.clear()
        let was = stack.top
        for isMovedOn in [false, true] {
            stack.editor.selection = stack.prompt
            try desk.press("You: Say Hello", on: stack.prompt)
            _ = stack.editor.makeEditingView()
            expect(stack.top > was)
            // Something else done meanwhile is a step of its own, that this is no part of.
            if isMovedOn { stack.editor.transact("Aside") { $0.update(note) { $0.box?.origin.x += 100 } } }
            stack.editor.endEditing()
            stack.editor.selection = nil
            desk.h.wait(1000)
            expectEqual(stack.top, was)
            if !isMovedOn { expect(!stack.editor.canUndo) }
        }
    },
    test("a card turned over with a turn open, undone and done again, is turned back into the room it left") {
        let stack = try Stack(gap: 54), desk = stack.desk, prompt = stack.prompt
        desk.answer(prompt, long)
        desk.answer(prompt, to: "Again", (1...34).map { "A line, \($0)." }.joined(separator: "\n"))
        desk.h.wait(300)
        let was = stack.top
        desk.board.look(at: prompt) { $0.unfolded.insert(desk.card(prompt).turns[0].id) }
        let open = stack.top
        desk.runs.turn(prompt)
        expectEqual(stack.top, was)
        for _ in 0..<2 {
            stack.editor.undo()
            desk.h.wait(300)
            expectEqual(stack.top, open)
            stack.editor.redo()
            desk.h.wait(300)
            expectEqual(stack.top, was)
        }
        desk.runs.turn(prompt)
        expectEqual(stack.top, open)
        desk.board.look(at: prompt) { $0.unfolded = [] }
        expectEqual(stack.top, was)
    },
    test("an answer typed longer and then as it was, at once or, with an earlier turn open, in two goes, leaves what's below where it was") {
        func lines(_ count: Int) -> String { (1...count).map { "A line, \($0)." }.joined(separator: "\n") }
        for (goes, isOpen) in [([[34], [3]], true), ([[34, 3]], true), ([[34, 3]], false)] {
            let stack = try Stack(gap: 2000), desk = stack.desk, prompt = stack.prompt, editor = stack.editor
            desk.answer(prompt, lines(3))
            desk.answer(prompt, to: "Again", lines(3))
            desk.h.wait(400)
            editor.transact { $0.update(stack.under) { $0.box?.origin.y -= stack.gap - stack.clear } }
            let was = stack.top, tall = stack.tall, turn = desk.card(prompt).turns[0].id
            if isOpen { desk.board.look(at: prompt) { $0.unfolded = [turn] } }
            desk.h.wait(1000)
            for counts in goes {
                let answer = try require(editor.shapeParts(of: prompt).last { $0.title.hasPrefix("Claude: ") })
                let reading = try Reading(desk, prompt, opening: answer)
                for count in counts { reading.retype(lines(count)) }
                expect(counts.last == 3 || stack.top > was + 300, "it makes its room")
                reading.leave()
                desk.h.wait(1000)
            }
            desk.board.look(at: prompt) { $0 = ThreadLook() }
            desk.h.wait(1000)
            expectEqual([stack.tall, stack.top], [tall, was], "\(goes), \(isOpen)")
        }
    },
    test("turned, unfolded, opened, typed in and undone at random: it never comes to lie over the card under it, which with all closed is as far down as the words need") {
        func lines(_ count: Int) -> String { (1...count).map { "A line, \($0)." }.joined(separator: "\n") }
        let parts = (1...6).map { "## Part \($0)\n\n" + String(repeating: "a line of \($0)\n", count: 8) }.joined()
        let said = [lines(3), lines(10), lines(24), parts, lines(34)], first = lines(24)
        @MainActor func asked(_ last: String) throws -> Stack {
            let stack = try Stack(gap: 2000)
            stack.desk.answer(stack.prompt, first)
            stack.desk.answer(stack.prompt, to: "Again", last)
            stack.desk.h.wait(400)
            return stack
        }
        let tall = try Dictionary(uniqueKeysWithValues: said.map { ($0, try asked($0).tall) })
        for seed in 1...12 as ClosedRange<UInt64> {
            var random = Dice(seed: seed)
            let began = said.randomElement(using: &random)!, stack = try asked(began), desk = stack.desk, prompt = stack.prompt, editor = stack.editor
            let slack: CGFloat = seed % 2 == 0 ? 0 : 100
            editor.transact { $0.update(stack.under) { $0.box?.origin.y -= stack.gap - stack.clear - slack } }
            editor.undoHistory.clear()
            let was = stack.top, turn = desk.card(prompt).turns[0].id
            var most = tall[began]!
            @MainActor func close() {
                desk.board.look(at: prompt) { $0 = ThreadLook() }
                editor.selection = nil
                desk.h.wait(1000)
            }
            for step in 0..<12 {
                let answer = editor.shapeParts(of: prompt).last { $0.title.hasPrefix("Claude: ") }
                switch Int.random(in: 0..<10, using: &random) {
                case 0: desk.runs.turn(prompt)
                case 1, 2:
                    if desk.board.look(of: prompt).unfolded.isEmpty, desk.words(prompt).folds.isEmpty { continue }
                    desk.board.look(at: prompt) { $0.unfolded.formSymmetricDifference([turn]) }
                case 3, 4: editor.shapeParts(of: prompt).filter { $0.title.hasPrefix("Part ") }.randomElement(using: &random)?.press(editor)
                case 5, 6:
                    // One with headings is typed in a part at a time.
                    guard let answer, desk.latest(prompt) != parts else { continue }
                    let reading = try Reading(desk, prompt, opening: answer), words = said.filter { $0 != parts }.randomElement(using: &random)!
                    for typed in [lines(60), "x", words] { reading.retype(typed) }
                    reading.leave()
                    most = max(most, tall[words]!)
                case 7:
                    guard answer != nil, let yours = editor.shapeParts(of: prompt).last(where: { $0.title.hasPrefix("You: ") }) else { continue }
                    editor.selection = prompt
                    yours.press(editor)
                    _ = editor.makeEditingView()
                    editor.endEditing()
                    editor.selection = nil
                case 8:
                    editor.undo()
                    if Bool.random(using: &random) { editor.redo() }
                default: close()
                }
                desk.h.wait(1000)
                expect(stack.gap >= stack.clear, "\(stack.gap): seed \(seed), step \(step)")
            }
            close()
            // What it's pushed by is as far as keeps it clear with its title.
            let grown = most - tall[began]!
            expect(stack.top >= was && stack.top <= was + (grown > 0 ? grown + 8 : 0), "\(stack.top), from \(was): seed \(seed)")
            let end = stack.top
            var steps = 0
            while editor.canUndo {
                editor.undo()
                steps += 1
            }
            desk.h.wait(1000)
            expectEqual(stack.top, was, "undone: seed \(seed)")
            for _ in 0..<steps { editor.redo() }
            close()
            expectEqual(stack.top, end, "done again: seed \(seed)")
        }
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
