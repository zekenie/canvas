@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import LanguageModels
import Mentions
import Prompts
import TestKit

/// Counts what's asked of whoever runs prompts.
@MainActor private final class RunSpy: PromptRunning {
    var asked: [String] = []
    func run(_ prompts: [ShapeID]) { asked.append("run") }
    func run(_ prompt: ShapeID, from turn: PartID) { asked.append("again") }
    func stop(_ prompt: ShapeID, at index: Int?) { asked.append("stop") }
    func turn(_ prompt: ShapeID) { asked.append("turn") }
}

@MainActor let contractTests = Suite("What one part asks another", [
    test("what a shape says of itself is chosen from once, by whoever said it, and not after it's taken back") {
        let h = try promptHarness(), it = h.skill(), board = try require(h.editor.promptBoard)
        var chosen: [String] = []
        let notice = CardNotice("Folder not found", tone: .amber, choices: [.init("find", "Find…"), .init("save", "Save Again")])
        board.say(notice, of: it.skill) { chosen.append($0) }
        expectEqual(board.notice(of: it.skill), notice)
        board.choose("save", of: it.skill)
        board.choose("other", of: it.skill)
        board.say(nil as CardNotice?, of: it.skill)
        board.choose("find", of: it.skill)
        expectEqual(chosen, ["save"])
    },
    test("a prompt stands as its runs do, and then as its answers do") {
        let h = try promptHarness(), fresh = h.prompt("a", at: .zero), prompt = h.asked("a", at: CGPoint(x: 0, y: 300)), board = try require(h.editor.promptBoard), turns = h.turns(of: prompt)
        expectEqual(board.standing(of: fresh), .notRun)
        board.say(TurnRuns(turns[0], [PromptRun(.ended(.finished)), PromptRun(.inLine(2))]), of: prompt)
        expectEqual(board.standing(of: prompt), .running)
        board.say(TurnRuns(PartID(), [PromptRun(.writing)]), of: prompt)
        expectEqual(board.standing(of: prompt), .stopped, "a run of a turn that was taken back is none of its card's")
        board.say(nil as TurnRuns?, of: prompt)
        for (outcomes, standing) in [([.finished, .finished], .finished), ([.finished, .stopped], .stopped), ([.stopped, .cutOff], .failed)] as [([AnswerOutcome], PromptStanding)] {
            h.editor.transact { $0.keep(outcomes.map { PromptAnswer(outcome: $0, at: .now) }, to: turns[0], of: turns) }
            expectEqual(board.standing(of: prompt), standing)
        }
    },
    test("a file is lit while any prompt reads it") {
        let h = try promptHarness(), it = h.skill(), a = h.prompt("a", at: .zero), b = h.prompt("b", at: .zero), board = try require(h.editor.promptBoard)
        board.say(reading: [it.main], by: a)
        board.say(reading: [it.main], by: b)
        board.say(reading: [], by: a)
        expect(board.isRead(it.main))
        board.say(reading: [], by: b)
        expect(!board.isRead(it.main))
    },
    test("a run is asked of a model as it was made: its text, its settings, and its files, one refused with why") {
        let run = PromptRequest.Run(model: "claude-x", effort: "low", skills: .init([.init("x", skill: ShapeID(), "Skill")]), message: "Do", files: [
            .init(FilePath("a.md")!, of: ShapeID(), .text("A")), .init(FilePath("b.sh")!, of: ShapeID(), .refused("Scripts don’t run here")),
        ])
        let asked = run.asked(maxTokens: 100)
        expectEqual([asked.system, asked.messages.first?.text, asked.model.id, asked.effort], ["Skill", "Do", "claude-x", "low"])
        expectEqual(asked.files?.files, [ModelFiles.File("a.md", text: "A"), ModelFiles.File("b.sh", refused: "Scripts don’t run here")])
        expectEqual(PromptRequest.Run(model: "m", message: "Do").asked(maxTokens: 1).system, nil)
        expectEqual(run.tokens, ModelTokens.estimate("Skill") + ModelTokens.estimate("Do"))
    },
    test("nothing but a person's press runs a prompt: no command of the kit's reaches it, nor making one, Undo, Redo or opening its file") {
        let h = try promptHarness(), spy = RunSpy()
        try require(h.editor.promptParts).runs = spy
        let prompt = h.prompt("Ask", at: .zero)
        h.editor.undo()
        h.editor.redo()
        h.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.text = "Ask more" } }
        h.editor.replaceFile(with: h.editor.file)
        expectEqual(spy.asked, [])
        // What an agent can ask is a `canvas` command, and the report names every one.
        let own = h.editor.registry.report.split(separator: "\n").filter { $0.hasPrefix("prompt") }
        expectEqual(own.count, 3)
        expect(!own.contains { $0.contains("command line") })
    },
])
