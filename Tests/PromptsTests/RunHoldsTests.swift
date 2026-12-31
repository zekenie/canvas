import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import Geometry
import LanguageModels
import Mentions
import os
import Prompts
import Selection
import TestKit

@MainActor private func draw(_ desk: Desk) { _ = renderBitmap(desk.editor, size: CGSize(width: 1000, height: 800)) }

/// A model that answers off the main thread, as the real ones do: asked, it waits for `speak()`, and says that it's thinking.
private struct ModelAway: LanguageModel {
    private let state = OSAllocatedUnfairLock(initialState: (isAsked: false, isDone: false))
    private let speech = AsyncStream<Void>.makeStream()

    var isAsked: Bool { state.withLock { $0.isAsked } }
    var isDone: Bool { state.withLock { $0.isDone } }
    func speak() { speech.continuation.finish() }

    func respond(to _: ModelRequest) async throws(LanguageModelError) -> ModelResponse { ModelResponse(text: "") }

    func stream(_: ModelRequest, events: @escaping @Sendable (ModelEvent) async -> Void) async throws(LanguageModelError) -> ModelResponse {
        state.withLock { $0.isAsked = true }
        for await _ in speech.stream {}
        await events(.thinking)
        state.withLock { $0.isDone = true }
        return ModelResponse(text: "")
    }
}

@MainActor let runHoldsTests = Suite("A run holds", [
    test("a board closed with its answer drawn is gone, and its run with it") {
        let model = ScriptedLanguageModel()
        model.queue("one")
        model.queue(script: [.text("so far"), .hold])
        weak var editor: CanvasEditor?
        do {
            let desk = try Desk(model: model), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
            editor = desk.editor
            desk.run(prompt)
            desk.over(prompt)
            draw(desk)
            desk.run(prompt)
            desk.until { model.waiting == 1 }
            draw(desk)
            expect(!desk.buttons(prompt).isEmpty)
        }
        expect(spinRunLoop(until: { model.answered == 2 }, timeout: 5), "its run was cancelled")
        expect(editor == nil)
    },
    // The real models answer off the main thread, and one may be saying something just as the window closes.
    test("a board closed with something its model said on the way is gone by the time that's heard, and nothing is read of it") {
        let model = ModelAway()
        weak var editor: CanvasEditor?
        do {
            let plugins = Desk.plugins(ScriptedLanguageModel()).map { $0 is LanguageModelsPlugin ? LanguageModelsPlugin(model: model) : $0 }
            let h = try EditorHarness(plugins: plugins)
            h.editor.turn(PromptKit.self, on: true)
            let prompt = h.prompt("a", at: .zero)
            editor = h.editor
            try require(h.editor.promptParts?.runs).run([prompt])
            spinRunLoop(until: { model.isAsked })
            model.speak()
            // The main thread is busy meanwhile, so what was said waits for it.
            usleep(50_000)
        }
        expect(editor == nil)
        spinRunLoop(until: { model.isDone })
    },
    test("its buttons, its corner and its rows are clicked where they're drawn") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "one")
        desk.model.queue("two")
        try desk.click("Run Again", of: prompt)
        desk.until { desk.kept(prompt).first?.text == "two" }
        try desk.click("Turn Over", of: prompt)
        expect(desk.board.look(of: prompt).isTurned)
        try desk.click("Turn Over", of: prompt)
        expect(!desk.board.look(of: prompt).isTurned)
        desk.model.queue(script: [.hold])
        try desk.click("Run Again", of: prompt)
        desk.until { desk.model.waiting == 1 }
        try desk.click("Stop", of: prompt)
        desk.settle()
        expectEqual(desk.board.standing(of: prompt), .stopped)
        expectEqual(desk.model.requests.count, 3)
    },
    test("two presses are one run: the second lands on a button that's off while it writes") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.model.holdsAnswers = true
        desk.model.queue("one")
        desk.run(prompt)
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        desk.run(prompt)
        desk.settle()
        expectEqual(desk.model.requests.count, 1)
        desk.end([prompt])
    },
    test("an answer that runs has its own Stop and the button under it waits: the button is Stop only where the face has none") {
        for models in [["claude-sonnet-5-6"], ["claude-sonnet-5-6", "claude-opus-5-6"]] {
            let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero), many = models.count > 1
            desk.models(models, on: prompt)
            desk.model.holdsAnswers = true
            desk.model.fallback = { _ in .success(ModelResponse(text: "more")) }
            desk.run(prompt)
            desk.until { desk.model.waiting == models.count }
            @MainActor func stops() -> [String] { desk.buttons(prompt).filter { $0.hasPrefix("Stop") } }
            expectEqual(stops(), [many ? "Stop All" : "Stop"])
            expectEqual(desk.button(prompt), many ? "Reply 2" : "Reply")
            try desk.press(many ? "Reply 2" : "Reply", on: prompt)
            desk.settle()
            expectEqual(desk.board.standing(of: prompt), .running, "greyed")
            if many {
                // One of them read: its own Stop, and the button waits still.
                desk.editor.shapeParts(of: prompt).first { $0.title.contains("Sonnet") }?.press(desk.editor)
                expectEqual(stops(), ["Stop"])
                expectEqual(desk.button(prompt), "Reply")
            }
            desk.runs.turn(prompt)
            expectEqual(desk.button(prompt), "Stop", "the back has no other")
            expectEqual(stops(), ["Stop"])
            desk.end([prompt])
        }
    },
    test("while one side of the talk runs, the other's button is Stop and stops all of it; the running side's waits") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.models(["claude-sonnet-5-6", "claude-opus-5-6"], on: prompt)
        desk.model.queue("one")
        desk.model.queue("two")
        desk.run(prompt)
        desk.over(prompt)
        // Asked anew, so there's a Before side to run on.
        desk.model.queue("three")
        desk.model.queue("four")
        desk.runs.run(prompt, from: try require(desk.card(prompt).turns.first?.id))
        desk.over(prompt)
        desk.model.holdsAnswers = true
        desk.model.fallback = { _ in .success(ModelResponse(text: "more")) }
        for asked in ["Before", "Now"] {
            // The side that's shown is called so, and has no press.
            @MainActor func look(_ side: String) throws { if desk.buttons(prompt).contains(side) { try desk.press(side, on: prompt) } }
            try look(asked)
            desk.run(prompt)
            desk.until { desk.model.waiting > 0 }
            // What was run is Now.
            try look("Now")
            expect(desk.button(prompt) != "Stop" && desk.buttons(prompt).contains("Stop All"), "\(asked): \(desk.buttons(prompt))")
            try look("Before")
            expectEqual(desk.button(prompt), "Stop", "\(asked)")
            expect(!desk.buttons(prompt).contains("Stop All"), "\(desk.buttons(prompt))")
            try desk.press("Stop", on: prompt)
            desk.settle()
            expect(desk.board.standing(of: prompt) != .running && desk.button(prompt) != "Stop", "\(asked)")
            while desk.model.waiting > 0 { desk.model.release() }
            desk.settle()
        }
    },
    test("a double click on Run is one ask that goes on, though a Stop comes under it") {
        for (models, isTurned) in [(1, false), (2, false), (1, true), (2, true)] {
            let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero), said = "\(models) \(isTurned ? "turned" : "front")"
            desk.models(Array(["claude-sonnet-5-6", "claude-opus-5-6"].prefix(models)), on: prompt)
            desk.model.holdsAnswers = true
            desk.model.fallback = { _ in .success(ModelResponse(text: "more")) }
            if isTurned { desk.runs.turn(prompt) }
            @MainActor func at(_ part: (ShapePart) -> Bool) throws -> CGPoint {
                desk.h.view(try require(desk.editor.shapeParts(of: prompt).first(where: part), "\(desk.buttons(prompt))").rect.center)
            }
            desk.h.click(at: try at { $0.id == AnyHashable("run") })
            desk.until { desk.model.waiting == models }
            // What the second click lands on once the run is under way, and the card to the front: a run's own Stop.
            let stop = try at { $0.title.hasPrefix("Stop") }
            desk.h.click(at: stop, clickCount: 2)
            desk.settle()
            expectEqual(desk.board.standing(of: prompt), .running, said)
            expectEqual(desk.model.requests.count, models, said)
            desk.h.click(at: stop)
            desk.settle()
            expect(desk.board.standing(of: prompt) != .running, "a press of its own stops: \(said)")
        }
    },
    test("Return or Space held on Run is one ask that goes on, and the button it was on isn't a Stop") {
        for (models, key) in [(1, "\r"), (2, "\r"), (1, " "), (2, " ")] {
            let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero), said = "\(models) \(key == " " ? "Space" : "Return")"
            desk.models(Array(["claude-sonnet-5-6", "claude-opus-5-6"].prefix(models)), on: prompt)
            desk.model.holdsAnswers = true
            desk.model.fallback = { _ in .success(ModelResponse(text: "more")) }
            desk.editor.selection = prompt
            desk.editor.focusPart("run", of: prompt)
            _ = desk.h.key(key)
            desk.until { desk.model.waiting == models }
            expectEqual(desk.button(prompt), models > 1 ? "Reply \(models)" : "Reply", said)
            for _ in 0..<3 { _ = desk.h.key(key, isRepeat: true) }
            desk.settle()
            expectEqual(desk.board.standing(of: prompt), .running, said)
            expectEqual(desk.model.requests.count, models, said)
            desk.end([prompt])
        }
    },
    test("a retry on Before is running: no press asks it again, from either side, and Stop reaches it") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.models(["claude-sonnet-5-6", "claude-opus-5-6"], on: prompt)
        desk.model.queue("one")
        desk.model.queue(.network("x"))
        desk.run(prompt)
        desk.over(prompt)
        let asked = try require(desk.card(prompt).turns.first?.id)
        // Asked anew, the turn goes to Before, with the answer it has and the one that failed.
        desk.model.queue("two")
        desk.model.queue("three")
        desk.runs.run(prompt, from: asked)
        desk.over(prompt)
        try desk.press("Before", on: prompt)
        expectEqual(desk.button(prompt), "Retry")
        desk.model.holdsAnswers = true
        desk.model.queue("four")
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        let sent = desk.model.requests.count
        expectEqual(desk.board.standing(of: prompt), .running)
        desk.run(prompt)
        desk.settle()
        try desk.press("Now", on: prompt)
        expectEqual(desk.button(prompt), "Stop", "Before runs, with no Stop on Now")
        desk.run(prompt)
        desk.runs.run(prompt, from: try require(desk.card(prompt).turns.first?.id))
        desk.settle()
        // One of Now's answers opened, its button still waits.
        desk.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("Sonnet") }?.press(desk.editor)
        expectEqual(desk.button(prompt), "Stop", "\(desk.buttons(prompt))")
        expectEqual(desk.model.requests.count, sent, "nothing was asked again")
        desk.runs.stop(prompt, at: nil)
        desk.settle()
        expectEqual(desk.board.standing(of: prompt), .finished, "Now's, as before")
        // The line is empty: four more go at once.
        let others = (0..<4).map { desk.h.prompt(MentionText([.text("p\($0)")]), at: CGPoint(x: 400, y: $0 * 200)) }
        desk.runs.run(others)
        desk.until { desk.model.waiting == 4 }
        desk.end(others)
    },
    test("it goes on with another board shown, and keeps its answer; the board it's on deleted, it stops") {
        let desk = try Desk(), pocket = ShapeRecord(Pocket(CGRect(x: 500, y: 0, width: 200, height: 200)))
        desk.editor.transact { $0.insert(pocket) }
        expect(desk.h.enter(pocket.id))
        let prompt = desk.h.prompt("a", at: .zero)
        desk.model.queue(script: [.text("half"), .hold, .text(" whole")])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        desk.editor.showBoard(.root)
        desk.model.release()
        desk.over(prompt)
        expectEqual(desk.latest(prompt), "half whole")
        expect(desk.h.enter(pocket.id))
        expectEqual(desk.says(prompt).first, "half whole")
        desk.model.queue(script: [.text("more"), .hold])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        desk.editor.showBoard(.root)
        desk.editor.transact("Delete") { $0.delete([pocket.id]) }
        desk.until { desk.model.answered == 2 }
        desk.editor.undo()
        expectEqual(desk.board.standing(of: prompt), .stopped)
    },
    test("another file put in place stops what's no longer there, and leaves what is") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.model.queue(script: [.text("a"), .hold, .text("b")])
        desk.model.queue(script: [.text("c"), .hold])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        let file = desk.editor.file, other = desk.h.prompt("b", at: CGPoint(x: 0, y: 300))
        desk.run(other)
        desk.until { desk.model.waiting == 2 }
        desk.editor.replaceFile(with: file)
        desk.settle()
        expectEqual(desk.model.answered, 1)
        expectEqual(desk.board.standing(of: prompt), .running)
        desk.model.release()
        desk.over(prompt)
        expectEqual(desk.latest(prompt), "ab")
    },
    test("an answer that comes while something is dragged or a step is open is no step of its own, and takes nothing of theirs") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40)), memo = desk.h.memo("m", at: CGPoint(x: 600, y: 400))
        desk.editor.undoHistory.seal()
        desk.model.queue(script: [.text("half"), .hold, .text(" whole")])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        desk.h.press(at: CGPoint(x: 650, y: 450))
        desk.h.drag(to: CGPoint(x: 700, y: 500), speed: 2)
        desk.h.wait(3500)
        expectEqual(desk.kept(prompt).first?.text, "half")
        desk.model.release()
        desk.until { desk.kept(prompt).first?.outcome == .finished }
        desk.h.drag(to: CGPoint(x: 720, y: 520), speed: 2)
        desk.h.release()
        desk.editor.undo()
        expectEqual(desk.editor.document[memo]?.box?.origin, CGPoint(x: 600, y: 400))
        expectEqual(desk.latest(prompt), "half whole")
        desk.editor.redo()
        expectEqual(desk.latest(prompt), "half whole")
    },

    test("while the others still run, one that's done is run again; stopped alone, the others go on") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.models(["m-one", "m-two"], on: prompt)
        desk.model.queue("uno")
        desk.model.queue(script: [.hold, .text("dos")])
        desk.run(prompt)
        desk.until { desk.model.answered == 1 && desk.model.waiting == 1 }
        try desk.press("m-one, finished", on: prompt)
        desk.model.queue(script: [.text("half"), .hold])
        try desk.press("Run Again", on: prompt)
        desk.until { desk.model.waiting == 2 }
        try desk.press("Stop", on: prompt)
        desk.settle()
        expectEqual(desk.board.standing(of: prompt), .running)
        desk.model.release()
        desk.until { desk.runsOf(prompt).isEmpty }
        expectEqual(desk.kept(prompt).map(\.text), ["half", "dos"])
    },
    test("a drag from an answer says nothing over what's locked, and copies nothing into it") {
        let desk = try Desk(), memo = desk.h.memo("mine", at: CGPoint(x: 500, y: 260)), prompt = desk.h.prompt("Say it", at: CGPoint(x: 40, y: 60))
        desk.answer(prompt, "Keep the zoom")
        let runner = try require(desk.editor.service(PromptRunner.self))
        desk.editor.selection = prompt
        @MainActor func drag() {
            desk.h.move(to: desk.dot(prompt))
            desk.h.press()
            desk.h.drag(to: CGPoint(x: 600, y: 320), speed: 2)
        }
        drag()
        expectEqual(runner.dragSays, "Add to note")
        desk.editor.cancel()
        desk.h.release()
        desk.editor.transact { $0.update(memo) { $0[Frozen.self] = true } }
        desk.h.wait(700)
        drag()
        expectEqual(runner.dragSays, nil)
        desk.h.release()
        desk.h.wait(700)
        expectEqual(desk.editor.document[memo]?.typed(as: Memo.self)?.props.text.plainText(), "mine")
    },
    test("a rehearsal draws the answer's side as the board does and runs nothing; gone, the runs go on") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, (1...6).map { "## Part \($0)\n\n" + String(repeating: "a line of \($0)\n", count: 15) }.joined())
        try desk.press("Part 2, collapsed", on: prompt)
        let height = desk.editor.shapeContext.frame(of: prompt)?.height
        do {
            let copy = desk.editor.rehearsal()
            withExtendedLifetime(copy) { expectEqual(copy.shapeContext.frame(of: prompt)?.height, height) }
        }
        desk.model.queue(script: [.text("so far"), .hold, .text(".")])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        do {
            let copy = desk.editor.rehearsal()
            withExtendedLifetime(copy) { expectEqual(copy.shapeContext.frame(of: prompt)?.height, desk.editor.shapeContext.frame(of: prompt)?.height) }
        }
        desk.settle()
        expectEqual(desk.board.standing(of: prompt), .running)
        desk.model.release()
        desk.until { desk.board.runs(of: prompt) == nil }
        expectEqual(desk.model.requests.count, 2)
    },

    test("an answer that has a command in it says it as words") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40)), other = desk.h.prompt("b", at: CGPoint(x: 40, y: 400))
        desk.answer(prompt, "Run !`git log`")
        desk.answer(other, "Run x`git log`")
        expectEqual(desk.editor.shapeContext.frame(of: prompt)?.height, desk.editor.shapeContext.frame(of: other)?.height, "nothing is said under it")
    },
    test("an answer with no words in it is none: nothing to keep or copy, and no room left for it") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let desk = try Desk(pasteboard: pasteboard), prompt = desk.h.prompt("a", at: .zero)
        for text in ["", " \n\n  \n"] {
            desk.model.queue(script: [.text(text), .end(.endTurn)])
            desk.run(prompt)
            desk.until { desk.board.runs(of: prompt) == nil }
            expectEqual(desk.says(prompt), ["finished 0.0 s"])
            desk.editor.selection = prompt
            for command in [CanvasCommand.copyAnswer, .keepAsNote] { expect(!desk.editor.canPerform(command, on: [prompt])) }
        }
    },
    test("every button is inside its card, however narrow") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 100, y: 100))
        desk.editor.transact { $0.update(prompt, as: PromptCard.self) { ($0.props.frame.size.width, $0.props.models) = (200, ["claude-opus-5-6", "claude-sonnet-5-6"]) } }
        @MainActor func check(_ when: String) throws {
            let card = try require(desk.editor.shapeContext.frame(of: prompt))
            for part in desk.editor.shapeParts(of: prompt) where !part.title.hasPrefix("Arrow ") { expect(card.contains(part.rect), "\(when): \(part.title) at \(part.rect), in \(card)") }
        }
        desk.model.queue("one")
        desk.model.queue(script: [.hold])
        desk.run(prompt)
        desk.until { desk.model.answered == 1 && desk.model.waiting == 1 }
        try check("one running")
        desk.end([prompt])
        try check("stopped")
        try desk.press("Claude Opus 5.6, finished", on: prompt)
        try check("one of them")
    },
    test("a long answer costs little as it's written") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        let words = (0..<700).map { "Line \($0) of an answer, with **some** `code` in it and more words after\n" }
        desk.model.queue(script: [.text(words.joined()), .hold, .text("a"), .hold])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        draw(desk)
        desk.model.release()
        let took = threadCPUTime {
            desk.until { desk.model.waiting == 1 }
            draw(desk)
        }
        expect(took < .milliseconds(100), "\(took)")
        desk.end([prompt])
    },
    test("a letter typed in a skill costs no more for a prompt that ran on it") {
        let model = ScriptedLanguageModel(), h = try EditorHarness(plugins: Desk.plugins(model))
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        h.editor.turn(PromptKit.self, on: true)
        let it = h.skill(saying: "# Hi\n"), small = h.file("small.md", "x\n", in: it.skill, at: CGPoint(x: 24, y: 200))
        for index in 0..<20 { h.file("f\(index).md", String(repeating: "Some words of a line that goes on.\n", count: 1_200), in: it.skill, at: CGPoint(x: 24, y: 300 + Double(index) * 120)) }
        @MainActor func letter() -> Duration {
            var best = Duration.seconds(100)
            for _ in 0..<5 {
                best = min(best, threadCPUTime { h.editor.transact { $0.update(small, as: SkillFile.self) { $0.props.text += "x" } } })
            }
            return best
        }
        let before = letter()
        let prompts = (0..<3).map { h.prompt("Try it", at: CGPoint(x: 1000, y: Double($0) * 300)) }
        let registry = h.editor.registry
        for prompt in prompts { h.editor.transact { _ = $0.join(prompt, to: it.skill, by: registry) } }
        let joined = letter()
        for prompt in prompts {
            model.queue("Yes")
            h.editor.promptParts!.runs!.run([prompt])
            spinRunLoop(until: { h.editor.file.latestAnswer(of: prompt)?.text == "Yes" }, timeout: 5)
            h.wait(60)
        }
        let ran = letter()
        expect(ran < joined + .milliseconds(4), "before \(before), joined \(joined), run \(ran)")
    },

])
