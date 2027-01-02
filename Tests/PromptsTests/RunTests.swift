import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import Foundation
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit
import Titles

@MainActor let runningTests = Suite("Running a prompt", [
    test("Run takes what's written as a turn, says it's thinking and then writing, lists what it read, and keeps the answer") {
        let desk = try Desk(), it = desk.h.skill(saying: "Write it well.\n"), style = desk.h.file("style.md", "Be short.", in: it.skill, at: CGPoint(x: 24, y: 200))
        let prompt = desk.h.prompt("Commit this", at: CGPoint(x: 600, y: 40))
        desk.join(prompt, to: it.skill)
        expectEqual(desk.button(prompt), "Run")
        desk.model.queue(script: [.hold, .read("style.md"), .text("Keep the zoom"), .hold, .text(" per board"), .end(.endTurn)])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        expectEqual(desk.board.standing(of: prompt), .running)
        expectEqual([desk.turns(prompt), [desk.card(prompt).text.plainText()]], [["Commit this"], [""]], "the box is empty, to write the next in")
        expectEqual(desk.words(prompt).turns.first?.you, "Commit this")
        expectEqual(desk.says(prompt), ["loaded commit-message 5", "thinking… 0 s"], "what went with it is said as it goes, before anything comes back")
        expect(desk.board.isRead(it.main), "and lit")
        expectEqual(desk.button(prompt), "Reply")
        desk.h.wait(1000)
        expect(desk.says(prompt).last?.hasPrefix("thinking… ") == true)
        expectEqual(desk.model.requests.count, 1)
        expectEqual([desk.model.requests[0].system, desk.model.requests[0].messages.first?.text], ["Write it well.\n", "Commit this"])

        desk.model.release()
        desk.until { desk.model.waiting == 1 }
        expectEqual(desk.runsOf(prompt).first?.text, "Keep the zoom")
        expectEqual(desk.says(prompt), ["loaded commit-message 5", "read style.md 3", "Keep the zoom", "writing…"])
        expect(desk.board.isRead(style) && desk.board.isRead(it.main), "what it opened is lit while it runs")
        expectEqual(desk.kept(prompt), [], "not a write a word")
        desk.h.wait(3100)
        expectEqual(desk.kept(prompt).map(\.text), ["Keep the zoom"])
        expectEqual(desk.kept(prompt).map(\.outcome), [.stopped])

        desk.model.release()
        desk.over(prompt)
        let answer = try require(desk.kept(prompt).first)
        expectEqual([answer.text, answer.model], ["Keep the zoom per board", "claude-sonnet-5-6"])
        expectEqual(answer.read.map(\.file), [it.main, style])
        expectEqual(desk.says(prompt), ["loaded commit-message 5", "read style.md 3", "Keep the zoom per board", "finished 0.0 s"])
        expectEqual(desk.button(prompt), "Run Again")
        expectEqual(desk.runsOf(prompt), [])
        expectEqual(desk.editor.announcements.filter { $0.hasSuffix("finished") }.count, 1)
        expect(!desk.board.isRead(style), "no longer lit, the card not selected")
        desk.editor.selection = prompt
        desk.settle()
        expect(desk.board.isRead(style), "lit while the card is selected")
    },
    test("four go at a time: the rest say how many are before them, and start on their own") {
        let desk = try Desk()
        desk.model.holdsAnswers = true
        desk.model.fallback = { _ in .success(ModelResponse(text: "done")) }
        let prompts = (0..<6).map { desk.h.prompt(MentionText([.text("p\($0)")]), at: CGPoint(x: 0, y: $0 * 200)) }
        desk.runs.run(prompts)
        desk.until { desk.model.waiting == 4 }
        expectEqual(desk.says(prompts[4]), ["waiting for 4 other runs"])
        expectEqual(desk.says(prompts[5]), ["waiting for 5 other runs"])
        desk.runs.stop(prompts[0], at: nil)
        desk.until { desk.model.waiting == 4 && desk.model.requests.count == 5 }
        expectEqual(desk.says(prompts[4]), ["thinking… 0 s"])
        expectEqual(desk.says(prompts[5]), ["waiting for 4 other runs"])
        try desk.press("Stop", on: prompts[5])
        expectEqual(desk.says(prompts[5]), ["stopped"], "one stopped in line never goes")
        desk.model.release()
        desk.until { prompts[1...4].allSatisfy { desk.board.standing(of: $0) == .finished } }
        expectEqual(desk.model.requests.count, 5)
    },
    test("Stop keeps what came, and what another prompt is sent of it is the last that finished") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.answer(prompt, "first")
        desk.write("more", on: prompt)
        desk.model.queue(script: [.text("half"), .hold])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        expectEqual(desk.editor.canPerform(.stopRun, on: [prompt]), true)
        expect(desk.editor.perform(.stopRun, on: [prompt]))
        desk.settle()
        expectEqual(desk.kept(prompt).map(\.text), ["half"])
        expectEqual(desk.says(prompt), ["half", "stopped"])
        expectEqual(desk.latest(prompt), "first")
        expectEqual(desk.editor.canPerform(.stopRun, on: [prompt]), false)

        desk.write("and more", on: prompt)
        desk.model.queue(.network("x"))
        desk.run(prompt)
        desk.over(prompt)
        expectEqual(desk.says(prompt), ["Offline"])
        expectEqual(desk.latest(prompt), "first")
        expectEqual(desk.words(prompt).turns.map(\.claude), [["first", "finished 0.0 s"], ["half", "stopped"], ["Offline"]], "each turn has its own")
    },
    test("one stopped before a word came says so, and still does with the file opened again") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.model.queue(script: [.hold])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        desk.end([prompt])
        expectEqual(desk.says(prompt), ["stopped"])
        desk.editor.replaceFile(with: desk.editor.file)
        expectEqual(desk.says(prompt), ["stopped"])
        expectEqual(desk.button(prompt), "Run Again")
    },
    test("each way it doesn't work says so on the turn's line, with what to do about it, and the one button says what it does") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        @MainActor func fails(_ script: [ScriptedStep], _ outcome: AnswerOutcome, says: String, link: String?, button: String, file: StaticString = #fileID, line: UInt = #line) {
            desk.run(prompt, script, file: file, line: line)
            expectEqual(desk.kept(prompt).first?.outcome, outcome, file: file, line: line)
            expectEqual(desk.says(prompt).last, says, file: file, line: line)
            expectEqual(desk.buttons(prompt).filter { ["Edit", "Settings…"].contains($0) }, link.map { [$0] } ?? [], file: file, line: line)
            expectEqual(desk.button(prompt), button, file: file, line: line)
            expectEqual(desk.turns(prompt), ["a"], "asked again, not added", file: file, line: line)
        }
        fails([.text("some"), .end(.maxTokens)], .cutOff, says: "cut off at the limit", link: nil, button: "Run Again")
        fails([.end(.refusal)], .declined, says: "Claude declined", link: "Edit", button: "Run Again")
        fails([.fail(.network("no route"))], .failed, says: "Offline", link: nil, button: "Retry")
        fails([.fail(.overloaded)], .failed, says: "Model overloaded", link: nil, button: "Retry")
        fails([.fail(.tooLong)], .failed, says: "Too long", link: "Edit", button: "Retry")
        fails([.fail(.outOfCredit)], .failed, says: "Out of credit", link: "Settings…", button: "Retry")
        fails([.fail(.unauthorized)], .failed, says: "API key rejected", link: "Settings…", button: "Retry")
        let limit = LanguageModelError.usageLimit(message: "Claude usage limit reached", resets: nil)
        fails([.fail(limit)], .failed, says: limit.message, link: "Settings…", button: "Retry")
        fails([.end(.refusal)], .declined, says: "Claude declined", link: "Edit", button: "Run Again")
        try desk.press("Edit", on: prompt)
        expectEqual(desk.editor.editingShapeID, prompt, "its words are opened")
    },
    test("a turn followed by another keeps how it ended, and offers nothing about it") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.run(prompt, [.end(.refusal)])
        desk.answer(prompt, to: "b", "yes")
        expectEqual(desk.words(prompt).turns.first?.claude, ["Claude declined"])
        expect(!desk.buttons(prompt).contains("Edit"))
    },
    test("a limit says when it resets, where the service says") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.model.queue(.usageLimit(message: "Claude usage limit reached", resets: Date(timeIntervalSinceNow: 3600)))
        desk.run(prompt)
        desk.over(prompt)
        expect(desk.says(prompt).last?.contains(" · resets ") == true)
    },
    test("busy says when it asks again, and is the only one that does") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.model.queue(script: [.waiting(.overloaded, seconds: 12), .hold, .text("ok")])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        expectEqual(desk.says(prompt), ["busy, trying again in 12 s"])
        expect(desk.buttons(prompt).contains("Stop"))
        desk.model.release()
        desk.over(prompt)
        desk.model.queue(.overloaded)
        desk.run(prompt)
        desk.over(prompt)
        desk.h.wait(60_000)
        desk.settle()
        expectEqual(desk.model.requests.count, 2, "nothing tries again after it failed")
    },
    test("not signed in: nothing is sent, the words stay in the box, and the foot says so with a way to Settings; signed in, it works") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.model.signedIn = nil
        desk.run(prompt)
        desk.until { desk.board.notice(of: prompt) != nil }
        expectEqual(desk.board.notice(of: prompt)?.words, "Not signed in to Claude")
        expect(desk.buttons(prompt).contains("Not signed in to Claude: Settings…"), "\(desk.buttons(prompt))")
        expectEqual(desk.button(prompt), nil)
        expectEqual([desk.turns(prompt), [desk.card(prompt).text.plainText()]], [[], ["a"]])
        expectEqual(desk.model.requests.count, 0)
        desk.model.signedIn = .apiKey
        desk.answer(prompt, "hello")
        expectEqual(desk.board.notice(of: prompt), nil)
    },
    test("what's empty isn't sent, and an empty row says it's needed") {
        let desk = try Desk(), prompt = desk.h.prompt("", at: .zero)
        desk.run(prompt)
        desk.settle()
        expectEqual([desk.model.requests.count, desk.turns(prompt).count], [0, 0])
        expectEqual(desk.editor.editingShapeID, prompt, "the box is opened, to write in")
        desk.editor.endEditing()
        desk.write("Say {{it}}", on: prompt)
        desk.run(prompt)
        desk.settle()
        expectEqual([desk.model.requests.count, desk.turns(prompt).count], [0, 0])
        expect(desk.buttons(prompt).contains { $0.contains("needed") }, "\(desk.buttons(prompt))")
    },
    test("several models are a row each: one is pressed to read it, and run again alone; Stop All stops the rest") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.models(["m-one", "m-two", "m-three"], on: prompt)
        expectEqual(desk.button(prompt), "Run 3")
        desk.model.queue(script: [.text("uno")])
        desk.model.queue(script: [.hold])
        desk.model.queue(.network("x"))
        desk.run(prompt)
        desk.until { desk.model.answered == 2 && desk.model.waiting == 1 }
        expectEqual(desk.says(prompt), ["m-one 0.0 s", "m-two thinking…", "m-three offline", "1 of 3 done"])
        expect(["m-one, finished", "m-two, thinking", "m-three, Offline", "Stop All"].allSatisfy(desk.buttons(prompt).contains))
        expectEqual(desk.button(prompt), "Reply 3")
        try desk.press("Stop All", on: prompt)
        desk.settle()
        expectEqual(desk.kept(prompt).map(\.outcome), [.finished, .stopped, .failed])
        expectEqual(desk.says(prompt).last, "1 of 3 done")
        expectEqual(desk.button(prompt), "Retry", "the one that failed, and neither the one that worked nor the one that was stopped")
        try desk.press("m-one, finished", on: prompt)
        expectEqual(desk.says(prompt), ["uno", "finished 0.0 s"])
        expectEqual(desk.words(prompt).header, "m-one, all runs")
        expectEqual(desk.button(prompt), "Run Again")
        try desk.press("m-one, all runs", on: prompt)
        try desk.press("m-three, Offline", on: prompt)
        expectEqual(desk.button(prompt), "Retry")
        desk.model.queue("tres")
        try desk.press("Retry", on: prompt)
        desk.until { desk.kept(prompt).last?.text == "tres" && desk.runsOf(prompt).isEmpty }
        expectEqual(desk.kept(prompt).map(\.text), ["uno", "", "tres"], "only that one went again")
        expectEqual(desk.model.requests.last?.model, .named("m-three"))
    },
    test("Retry asks what failed where it stands: the runs that worked stay, and the turn and what was Before are as they were") {
        let desk = try Desk(), it = desk.h.skill(saying: "Say why.\n"), prompt = desk.h.prompt("a", at: CGPoint(x: 600, y: 40))
        desk.join(prompt, to: it.skill)
        desk.models(["m-one", "m-two", "m-three"], on: prompt)
        desk.model.queue(script: [.text("uno")])
        desk.model.queue(.network("x"))
        desk.model.queue(.network("x"))
        desk.run(prompt)
        desk.until { desk.model.answered == 3 && desk.board.runs(of: prompt) == nil }
        let turn = desk.card(prompt).turns.map(\.id)
        expectEqual(desk.button(prompt), "Retry 2", "one button for both")
        desk.h.write(it.main, "Say why, briefly.\n")
        desk.model.queue("dos")
        desk.model.queue("tres")
        desk.run(prompt)
        desk.until { desk.kept(prompt).map(\.text) == ["uno", "dos", "tres"] && desk.board.runs(of: prompt) == nil }
        expectEqual(desk.model.requests.count, 5, "only those two went again")
        expectEqual(Set(desk.model.requests.suffix(2).compactMap(\.model.id)), ["m-two", "m-three"])
        expectEqual(desk.model.requests.suffix(2).map(\.system), ["Say why, briefly.\n", "Say why, briefly.\n"], "with the skill as it is now")
        expectEqual(desk.model.requests.suffix(2).map { $0.messages.map(\.text) }, [["a"], ["a"]], "and what was said as it was said")
        expectEqual(desk.card(prompt).turns.map(\.id), turn)
        expect(desk.card(prompt).before == nil)
    },
    test("what a file was refused for, and a file that isn't there, are said among those read") {
        let desk = try Desk(), it = desk.h.skill()
        desk.h.file("scripts/run.py", "print()", in: it.skill, at: CGPoint(x: 24, y: 200))
        let prompt = desk.h.prompt("Go", at: CGPoint(x: 600, y: 40))
        desk.join(prompt, to: it.skill)
        desk.run(prompt, [.read("scripts/run.py"), .read("nothing.md"), .text("ok")])
        expect(desk.says(prompt).contains("read scripts/run.py can’t run here"), "\(desk.says(prompt))")
        expect(desk.says(prompt).contains("read nothing.md no such file"))
    },
    test("deleting its card stops it and keeps what came; Undo brings the card and its answer, and takes no run back") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.model.queue(script: [.text("half"), .hold])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        desk.editor.transact("Delete") { $0.delete([prompt]) }
        desk.until { desk.model.answered == 1 }
        desk.editor.undo()
        expectEqual(desk.board.standing(of: prompt), .stopped)
        expectEqual(desk.says(prompt), ["half", "stopped"])
    },
    test("closing the board and quitting stop every run") {
        let model = ScriptedLanguageModel()
        model.queue(script: [.text("a"), .hold])
        do {
            let desk = try Desk(model: model), prompt = desk.h.prompt("a", at: .zero)
            desk.run(prompt)
            desk.until { model.waiting == 1 }
        }
        expect(spinRunLoop(until: { model.answered == 1 }, timeout: 5), "the editor going cancels its runs")

        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.model.queue(script: [.text("so far"), .hold])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
        expectEqual(desk.kept(prompt).map(\.text), ["so far"], "written before the app goes")
        desk.until { desk.model.answered == 1 }
    },
    test("two boards share the four at a time and nothing else") {
        let model = ScriptedLanguageModel()
        model.holdsAnswers = true
        let registry = try Registry(plugins: Desk.plugins(model))
        let one = try Desk(model: model, registry: registry), two = try Desk(model: model, registry: registry)
        let firsts = (0..<3).map { one.h.prompt(MentionText([.text("p\($0)")]), at: CGPoint(x: 0, y: $0 * 200)) }, seconds = (0..<2).map { two.h.prompt(MentionText([.text("q\($0)")]), at: CGPoint(x: 0, y: $0 * 200)) }
        one.runs.run(firsts)
        one.until { model.waiting == 3 }
        two.runs.run(seconds)
        two.until { model.waiting == 4 }
        expectEqual(two.says(seconds[1]), ["waiting for 4 other runs"])
        expectEqual(one.runsOf(seconds[1]), [])
        for prompt in firsts { one.runs.stop(prompt, at: nil) }
        two.until { model.requests.count == 5 }
        expectEqual(two.says(seconds[1]), ["thinking… 0 s"])
        two.end(seconds)
    },
    test("nothing runs by itself: not Undo, not Redo, not a file opened with answers, not a selection") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.answer(prompt, "x")
        desk.editor.replaceFile(with: desk.editor.file)
        desk.editor.undo()
        desk.editor.redo()
        desk.editor.selection = prompt
        desk.h.wait(60_000)
        desk.settle()
        expectEqual(desk.model.requests.count, 1)
    },
    test("Turn Over is a button, the count and O, from before anything ran, and stops nothing; running turns nothing over") {
        let desk = try Desk(reducesMotion: false), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.editor.selection = prompt
        @MainActor func isTurned() -> Bool { desk.board.look(of: prompt).isTurned }
        try desk.press("Turn Over", on: prompt)
        desk.h.wait(400)
        expect(isTurned())
        try desk.press(try require(desk.count(prompt)), on: prompt)
        desk.h.wait(400)
        expect(!isTurned(), "the count, on either side")
        desk.model.queue(script: [.hold, .text("done")])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        desk.h.wait(400)
        expect(!isTurned(), "the answer comes on the front")
        expect(desk.h.key("o"))
        expect(!isTurned(), "half way round first")
        desk.h.wait(400)
        expect(isTurned())
        expectEqual(desk.board.standing(of: prompt), .running)
        expect(desk.h.key(Chord(".", .command)), "⌘. stops it")
        desk.settle()
        expectEqual(desk.board.standing(of: prompt), .stopped)
        desk.end([prompt])
    },
    test("with less motion it turns at once") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
        desk.runs.turn(prompt)
        expect(desk.board.look(of: prompt).isTurned)
        desk.runs.turn(prompt)
        expect(!desk.board.look(of: prompt).isTurned)
    },
])
