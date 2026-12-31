@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Mentions
import Prompts
import TestKit

@MainActor let keptValueTests = Suite("What the file keeps outside undo", [
    test("a prompt's answers are written alone, no step holds them, and Undo of what came before leaves them") {
        let h = try promptHarness(), a = h.asked("a", at: .zero), b = h.asked("b", at: CGPoint(x: 500, y: 0))
        h.keep("one", for: a)
        h.keep("two", for: b)
        let turn = h.turns(of: b)[0]
        expectEqual(h.editor.file.latestAnswer(of: a)?.text, "one")
        h.editor.undo()
        h.editor.undo()
        expectEqual(h.editor.document[b], nil)
        expectEqual(h.editor.file.answers(to: turn).map(\.text), ["two"], "kept for the prompt Undo may bring back")
        h.editor.redo()
        h.editor.redo()
        expectEqual(h.editor.file.latestAnswer(of: b)?.text, "two")
    },
    test("a pull's lines are written alone, and written again as they are change nothing") {
        let h = try promptHarness(), it = h.skill()
        h.editor.transact { $0.keep(["a": [PulledLine("x")], "b": []], of: it.main) }
        let kept = h.editor.file[PulledLinesProperty.self]
        h.editor.transact { $0.keep(["a": [PulledLine("x")]], of: it.main) }
        expectEqual(h.editor.file[PulledLinesProperty.self], kept)
        h.editor.transact { $0.keep(["b": [PulledLine("y")]], of: it.main) }
        expectEqual(h.editor.file[PulledLinesProperty.self]["a", on: it.main], [PulledLine("x")])
        expectEqual(h.editor.file[PulledLinesProperty.self]["b", on: it.main], [PulledLine("y")])
    },
    test("as a file opens, what's kept of prompts it no longer has, and of pulls no page has, is dropped; a file with none left over isn't edited") {
        let h = try promptHarness(), it = h.skill(saying: PullMarker.text("a")), a = h.asked("a", at: CGPoint(x: 900, y: 0)), b = h.asked("b", at: CGPoint(x: 1400, y: 0))
        h.editor.transact {
            $0.keep(["a": [PulledLine("x")], "gone": [PulledLine("y")]], of: it.main)
        }
        h.keep("one", for: a)
        h.keep("two", for: b)
        let turn = h.turns(of: b)[0]
        h.editor.transact { $0.delete([b]) }
        let saved = h.editor.file, other = try promptHarness()
        var edits = 0
        other.editor.undoHistory.didChange = { if $0 != .cleared { edits += 1 } }
        other.editor.replaceFile(with: saved)
        other.scheduler.advance(by: .zero)
        expectEqual(other.editor.file.latestAnswer(of: a)?.text, "one")
        expectEqual(other.editor.file.answers(to: turn), [])
        expectEqual(other.editor.file[PulledLinesProperty.self].pulls.map(\.id), ["a"])
        expectEqual(edits, 1)
        expect(!other.editor.canUndo)
        other.editor.replaceFile(with: other.editor.file)
        other.scheduler.advance(by: .zero)
        expectEqual(edits, 1)
    },
    test("the answer a prompt gives is its last turn's first that finished, or one cut off; with neither, the turn before's; and what was stopped only where there's no other") {
        let none = PromptAnswer(outcome: .failed, at: .now), cut = PromptAnswer(text: "half", outcome: .cutOff, at: .now), done = PromptAnswer(text: "whole", at: .now), stopped = PromptAnswer(text: "some", outcome: .stopped, at: .now)
        func latest(_ turns: [PromptAnswer]...) -> String? {
            let card = PromptCard(turns: turns.map { _ in PromptTurn(text: "a") })
            var kept = KeptAnswers()
            for (turn, answers) in zip(card.turns, turns) { kept[turn.id] = answers }
            return kept.latest(of: card)?.text
        }
        expectEqual(latest([none, cut, done]), "whole")
        expectEqual(latest([done], [none, cut]), "half")
        expectEqual(latest([done], [none]), "whole")
        expectEqual(latest([done], [stopped]), "whole")
        expectEqual(latest([none], [stopped]), "some")
        expectEqual(latest([none]), nil)
    },
    test("a text sent to many turns is kept once, and goes with the last of them") {
        let h = try promptHarness(), a = h.asked("a", "b", at: .zero), turns = h.turns(of: a), id = KeptAnswers.id(of: "a skill")
        for turn in turns {
            h.editor.transact { $0.keep([PromptAnswer(text: "x", read: [FileRead(path: "SKILL.md", wasGiven: true, text: id)], at: .now)], saying: [id: "a skill"], to: turn, of: turns) }
        }
        expectEqual(h.editor.file[PromptAnswersProperty.self].texts, [id: "a skill"])
        expectEqual(h.editor.file[PromptAnswersProperty.self].text(id), "a skill")
        h.editor.transact { $0.delete([a]) }
        let other = try promptHarness()
        other.editor.replaceFile(with: h.editor.file)
        other.scheduler.advance(by: .zero)
        expectEqual(other.editor.file[PromptAnswersProperty.self], KeptAnswers())
    },
    test("a prompt laid out by its answers is laid out again as they change") {
        let h = try promptHarness(), a = h.asked("a", at: .zero), revision = h.editor.layoutRevision
        h.keep("one", for: a)
        expect(h.editor.layoutRevision != revision)
    },
])

extension EditorHarness {
    /// A prompt that was asked each of `turns`, with nothing kept of what came of them. Asked in a step of its own: one that comes with turns
    /// this file has no answers to is another file's.
    func asked(_ turns: MentionText..., at origin: CGPoint) -> ShapeID {
        let prompt = prompt("", at: origin)
        editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.turns = turns.map { PromptTurn(text: $0) } } }
        return prompt
    }

    func turns(of prompt: ShapeID) -> [PartID] { editor.shape(inFile: prompt)?.typed(as: PromptCard.self)?.props.turns.map(\.id) ?? [] }

    /// Keeps an answer to a prompt's last turn.
    func keep(_ text: String, _ outcome: AnswerOutcome = .finished, for prompt: ShapeID) {
        let turns = turns(of: prompt)
        editor.transact { $0.keep([PromptAnswer(text: text, outcome: outcome, at: Date(timeIntervalSinceReferenceDate: 0))], to: turns.last!, of: turns) }
    }
}
