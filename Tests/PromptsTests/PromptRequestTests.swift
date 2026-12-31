import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit

/// The request a prompt would send now, as whoever runs it asks.
@MainActor private func request(_ h: EditorHarness, _ prompt: ShapeID) throws -> PromptRequest {
    try require(h.editor.promptParts?.prompt?.request(of: prompt, at: nil))
}

@MainActor private func joined(_ h: EditorHarness, _ prompt: ShapeID, to skill: ShapeID) {
    let registry = h.editor.registry
    _ = h.editor.transact("Join") { $0.join(prompt, to: skill, by: registry) }
}

@MainActor private func fill(_ h: EditorHarness, _ prompt: ShapeID, _ name: String, _ cards: [ShapeID]) {
    for card in cards { _ = h.editor.transact("Fill") { $0.put(card, called: "old name", in: prompt, at: name) } }
}

@MainActor let promptRequestTests = Suite("What a prompt sends", [
    test("with a skill, the system text is SKILL.md under its front matter, and the folder's other files are there to be read") {
        let h = try promptHarness(), it = h.skill(saying: "---\nname: commit-message\n---\n\n# Commit messages\nSay why.\n")
        h.file("examples.md", "An example", in: it.skill, at: CGPoint(x: 24, y: 160))
        h.file("scripts/run.sh", "#!/bin/sh\necho no", in: it.skill, at: CGPoint(x: 24, y: 280))
        let prompt = h.prompt("Write it", at: CGPoint(x: 700, y: 0))
        joined(h, prompt, to: it.skill)
        let made = try request(h, prompt)
        expectEqual(made.obstacles, [])
        expectEqual(made.runs.count, 1)
        let run = try require(made.runs.first)
        expectEqual(run.skills.system, "# Commit messages\nSay why.\n")
        expectEqual(run.message, "Write it")
        expectEqual(run.model, "claude-sonnet-5-6")
        expectEqual(run.effort, "medium")
        expectEqual(run.files.map(\.path.text), ["examples.md", "scripts/run.sh"])
        expectEqual(run.files.first?.content, .text("An example"))
        expectEqual(run.files.last?.content, .refused("Scripts don’t run here"), "a script is never run, and isn't read")
    },
    test("with no skill there is no system text and nothing to read") {
        let h = try promptHarness(), run = try require(try request(h, h.prompt("Hello", at: .zero)).runs.first)
        expectEqual(run.skills.system, nil)
        expectEqual(run.files.count, 0)
    },
    test("a blank and an @ card are the card's words, a short one in the sentence and a long one apart under its title") {
        let h = try promptHarness()
        let short = h.memo("the zoom", at: CGPoint(x: 500, y: 0)), long = h.memo("one\ntwo", "Notes", at: CGPoint(x: 800, y: 0))
        let prompt = h.prompt(MentionText([.text("Say why {{what}} changed, for "), .mention(PartAddress(long), label: "Notes"), .text(" please")]), at: .zero)
        fill(h, prompt, "what", [short])
        expectEqual(try request(h, prompt).runs.first?.message, "Say why the zoom changed, for\n\n## Notes\n\none\ntwo\n\nplease")
    },
    test("several in a row run once for each, and several models once on each, and the blanks multiply") {
        let h = try promptHarness()
        let cards = (0..<3).map { h.memo(MentionText([.text("v\($0)")]), at: CGPoint(x: 400 * Double($0 + 1), y: 0)) }
        let prompt = h.prompt("{{a}} and {{b}}", at: .zero)
        fill(h, prompt, "a", [cards[0], cards[1]])
        fill(h, prompt, "b", [cards[2]])
        h.editor.transact("Models") { $0.update(prompt, as: PromptCard.self) { $0.props.models = ["claude-sonnet-5-6", "claude-opus-5-6"] } }
        let made = try request(h, prompt)
        expectEqual(made.runs.map { "\($0.model) \($0.message)" }, [
            "claude-sonnet-5-6 v0 and v2", "claude-opus-5-6 v0 and v2", "claude-sonnet-5-6 v1 and v2", "claude-opus-5-6 v1 and v2"])
        expectEqual(made.runs.first?.filled["a"]?.card, cards[0])
    },
    test("an empty row, a deleted card, a shape with no words and a prompt with no answer keep it from going") {
        let h = try promptHarness()
        let card = h.memo("x", "Keep the zoom", at: CGPoint(x: 500, y: 0)), other = h.prompt("unasked", at: CGPoint(x: 0, y: 500))
        let prompt = h.prompt("{{a}} {{b}} {{c}}", at: .zero)
        fill(h, prompt, "b", [card])
        fill(h, prompt, "c", [other])
        h.editor.transact("Delete") { $0.delete([card]) }
        expectEqual(try request(h, prompt).obstacles, [.needed(blank: "a"), .gone(blank: "b", label: "old name"), .noAnswer(prompt: other)])
        expectEqual(try request(h, h.prompt("", at: CGPoint(x: 0, y: 900))).obstacles, [.noWords])
    },
    test("it's made again as soon as what it's made of changes: a file's words, the arrow, a card's words") {
        let h = try promptHarness(), it = h.skill(saying: "One"), prompt = h.prompt("{{a}}", at: CGPoint(x: 700, y: 0)), card = h.memo("x", at: CGPoint(x: 1200, y: 0))
        fill(h, prompt, "a", [card])
        expectEqual(try request(h, prompt).runs.first?.skills.system, nil)
        joined(h, prompt, to: it.skill)
        expectEqual(try request(h, prompt).runs.first?.skills.system, "One")
        h.editor.transact("Type") { $0.update(it.main, as: SkillFile.self) { $0.props.text = "Two" } }
        h.editor.transact("Type") { $0.update(card, as: Memo.self) { $0.props.text = "y" } }
        h.file("late.md", "z", in: it.skill, at: CGPoint(x: 24, y: 200))
        let run = try require(try request(h, prompt).runs.first)
        expectEqual([run.skills.system ?? "", run.message] + run.files.map(\.path.text), ["Two", "y", "late.md"])
    },
    test("more than a model takes, with room left to answer, isn't sent") {
        let h = try promptHarness(), prompt = h.prompt(MentionText([.text(String(repeating: "a", count: 3_000_000))]), at: .zero)
        let obstacles = try request(h, prompt).obstacles
        guard case .tooLong(let model, let most)? = obstacles.first else { return expect(false, "\(obstacles)") }
        expectEqual(model, "claude-sonnet-5-6")
        expect(most > 900_000 && most <= 1_000_000, "\(most) is what leaves it room")
    },
    test("rows full of cards multiply past the limit, counted and not made") {
        let h = try promptHarness()
        let cards = (0..<12).map { h.memo(MentionText([.text("card \($0) " + String(repeating: "word ", count: 100))]), at: CGPoint(x: 400 * Double($0 + 1), y: 0)) }
        let prompt = h.prompt("{{a}} {{b}} {{c}} {{d}}", at: .zero)
        for (count, blanks) in [(1728, ["a", "b", "c"]), (20736, ["d"])] {
            h.editor.transact { t in for blank in blanks { for card in cards { _ = t.put(card, called: "c", in: prompt, at: blank) } } }
            var made: PromptRequest?
            let took = threadCPUTime { made = h.editor.promptParts?.prompt?.request(of: prompt, at: nil) }
            let request = try require(made)
            expectEqual(request.count, count)
            expectEqual(request.runs.count, 1, "past the limit only each row's first card is made")
            expectEqual(request.obstacles.filter { $0 != .needed(blank: "d") }, [.tooMany(runs: count)])
            expect(h.editor.shapeParts(of: prompt).map(\.title).contains("Run \(count)"))
            expect(h.editor.shapeParts(of: prompt).map(\.title).contains("at most 100 runs, what’s sent"))
            h.editor.promptParts?.runs?.run([prompt])
            expectEqual(h.editor.promptBoard?.runs(of: prompt), nil)
            expect(took < .milliseconds(100), "\(count) runs counted in \(took)")
            let again = threadCPUTime {
                h.editor.transact { $0.update(cards[0], as: Memo.self) { $0.props.text = $0.props.text.appending("x") } }
                _ = h.editor.shapeParts(of: prompt)
            }
            expect(again < .milliseconds(100), "\(count): a letter typed in a card, \(again)")
        }
    },
])
