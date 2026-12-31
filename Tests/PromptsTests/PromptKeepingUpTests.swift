import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Geometry
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit
import Titles

@MainActor private func props(_ h: EditorHarness, _ prompt: ShapeID) -> PromptCard? { h.editor.document[prompt]?.typed(as: PromptCard.self)?.props }

@MainActor private func title(_ h: EditorHarness, _ prompt: ShapeID, _ starts: String) -> String? { h.editor.shapeParts(of: prompt).map(\.title).first { $0.hasPrefix(starts) } }

@MainActor private func sent(_ h: EditorHarness, _ prompt: ShapeID) throws -> PromptRequest { try require(h.editor.promptParts?.prompt?.request(of: prompt, at: nil)) }

@MainActor private func fill(_ h: EditorHarness, _ prompt: ShapeID, _ name: String, _ card: ShapeID, _ label: String = "C") {
    _ = h.editor.transact("Fill") { $0.put(card, called: label, in: prompt, at: name) }
}

@MainActor private func joined(_ h: EditorHarness, _ prompt: ShapeID, to skill: ShapeID) {
    let registry = h.editor.registry
    _ = h.editor.transact("Join") { $0.join(prompt, to: skill, by: registry) }
}

@MainActor let promptKeepingUpTests = Suite("A prompt keeps up", [
    test("a card deleted and brought back by Undo is sent again") {
        let h = try promptHarness(), card = h.memo("x", "C", at: CGPoint(x: 500, y: 0)), prompt = h.prompt("{{a}}", at: .zero)
        fill(h, prompt, "a", card)
        let before = title(h, prompt, "about")
        h.editor.transact("Delete") { $0.delete([card]) }
        expectEqual(try sent(h, prompt).obstacles, [.gone(blank: "a", label: "C")])
        expectEqual(title(h, prompt, "a:"), "a: C · gone")
        h.editor.undo()
        expectEqual(try sent(h, prompt).obstacles, [])
        expectEqual(title(h, prompt, "a:"), "a: x, from C, note")
        expectEqual(title(h, prompt, "about"), before)
    },
    test("a card on another board is read as it is there, its words and its name") {
        let h = try promptHarness(), pocket = ShapeRecord(Pocket(CGRect(x: 900, y: 0, width: 200, height: 200)))
        h.editor.transact { $0.insert(pocket) }
        let prompt = h.prompt("{{a}}", at: .zero)
        expect(h.enter(pocket.id))
        let card = h.memo("x", "C", at: .zero)
        h.editor.showBoard(.root)
        fill(h, prompt, "a", card)
        _ = title(h, prompt, "about")
        h.editor.transact(on: BoardID(owner: pocket.id), "Type") { $0.update(card, as: Memo.self) { $0.props.text = "one two three four five six seven eight"; $0[TitleProperty.self] = "D" } }
        expectEqual(title(h, prompt, "a:"), "a: one two three four five six seven eight, from D, note")
        expect(title(h, prompt, "about") != "about 1 tokens in, what’s sent")
    },
    test("a card called by its first line is named by it, in a row and as an @") {
        let h = try promptHarness(), card = h.memo("Keep the zoom", at: CGPoint(x: 600, y: 300)), prompt = h.prompt("Write {{a}}", at: .zero)
        let row = try require(h.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("a:") })
        h.press(at: CGPoint(x: 610, y: 310))
        h.drag(to: CGPoint(x: row.rect.midX, y: row.rect.midY))
        h.release()
        let label = try require(props(h, prompt)?.values(of: "a").first).label
        expect(!label.isEmpty)
        expect(title(h, prompt, "a:") != "a: ", "\(title(h, prompt, "a:") ?? "")")
    },
    test("a pull's new lines, a file moved in from another skill and a shape moved into a frame are read") {
        let h = try promptHarness(), it = h.skill(saying: "Top\n\(PullMarker.text("a"))\n"), prompt = h.prompt("{{a}}", at: CGPoint(x: 700, y: 0))
        joined(h, prompt, to: it.skill)
        let other = h.skill("other", at: CGRect(x: 0, y: 900, width: 520, height: 400)), loose = h.file("late.md", "z", in: other, at: CGPoint(x: 24, y: 940))
        let box = ShapeRecord(Corral(CGRect(x: 1200, y: 0, width: 900, height: 900)))
        h.editor.transact { $0.insert(box) }
        let memo = h.memo("inside", at: CGPoint(x: 1220, y: 20)), late = h.memo("later", at: CGPoint(x: 1220, y: 420))
        h.editor.put([memo], in: box.id)
        fill(h, prompt, "a", box.id)
        let before = title(h, prompt, "about")
        h.editor.transact { $0.keep(["a": [PulledLine("one and a good many words more")]], of: it.main) }
        let pulled = title(h, prompt, "about")
        expect(before != pulled, "\(pulled ?? "")")
        h.editor.put([late], in: box.id)
        expect(title(h, prompt, "about") != pulled)
        h.editor.put([loose], in: it.skill)
        expectEqual(try sent(h, prompt).runs.first?.files.map(\.path.text), ["late.md"])
    },
    test("an answer another prompt gets is sent") {
        let h = try promptHarness(), other = h.asked("unasked", at: CGPoint(x: 0, y: 500)), prompt = h.prompt("{{a}}", at: .zero)
        fill(h, prompt, "a", other)
        expectEqual(title(h, prompt, "a:"), "a: Untitled Prompt · no answer yet")
        h.keep("Done", for: other)
        expectEqual(try sent(h, prompt).obstacles, [])
        expect(title(h, prompt, "a:")?.contains("·") == false, "\(title(h, prompt, "a:") ?? "")")
    },
    test("an arrow taken from one prompt to another takes the skill with it") {
        let h = try promptHarness(), it = h.skill(saying: "One"), a = h.prompt("a", at: CGPoint(x: 700, y: 0)), b = h.prompt("b", at: CGPoint(x: 700, y: 500))
        joined(h, a, to: it.skill)
        _ = (title(h, a, "skill"), title(h, b, "skill"))
        let arrow = try require(h.editor.arrows(of: a).first)
        h.editor.transact("Move") { $0.update(arrow, as: Link.self) { $0.props.to = b } }
        expectEqual([title(h, a, "skill"), title(h, b, "skill")], ["skill: none", "skill: commit-message"])
    },
    test("a renamed skill is called by its new name, and a card in the words by its own") {
        let h = try promptHarness(), it = h.skill(), card = h.memo("x", "C", at: CGPoint(x: 1200, y: 0))
        let prompt = h.prompt(MentionText([.text("For "), .mention(PartAddress(card), label: "C")]), at: CGPoint(x: 700, y: 0))
        joined(h, prompt, to: it.skill)
        _ = title(h, prompt, "skill")
        h.editor.transact("Rename") { $0.update(it.skill) { $0[TitleProperty.self] = "other" } }
        expectEqual(title(h, prompt, "skill"), "skill: other")
    },
    test("a picture of a board, drawn once, asks no model") {
        let h = try promptHarness(), prompt = h.prompt("a", at: .zero)
        h.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.models = ["claude-opus-4"] } }
        try require(h.editor.languageModel as? ScriptedLanguageModel).models = ModelCatalog(ModelCatalog.shipped.models, isComplete: true)
        let copy = h.editor.rehearsal()
        _ = renderBitmap(copy, size: CGSize(width: 400, height: 400), scale: 1, dark: false)
        let end = Date(timeIntervalSinceNow: 0.1)
        spinRunLoop { Date() > end }
        expectEqual(copy.shapeParts(of: prompt).map(\.title).first { $0.hasPrefix("model") }, "model: claude-opus-4")
    },
    test("an emoji isn't cut by a card let go on it, nor a {{name}}") {
        let h = try promptHarness(), card = h.memo("x", "C", at: CGPoint(x: 600, y: 300))
        for (words, x) in [("👍🏽👍🏽👍🏽👍🏽", 30.0), ("👍🏽👍🏽👍🏽👍🏽", 38.0), ("a {{change}} b", 60.0), ("a {{change}} b", 90.0)] {
            let prompt = h.prompt(MentionText([.text(words)]), at: .zero)
            h.press(at: CGPoint(x: 610, y: 310))
            h.drag(to: CGPoint(x: x, y: 22))
            h.release()
            let said = try require(props(h, prompt)).text.runs.compactMap { if case .text(let words) = $0 { words.trimmingCharacters(in: .whitespaces) } else { nil } }
            let kept = said.joined(separator: " ").replacingOccurrences(of: "{{C}}", with: "")
            expect(kept.replacingOccurrences(of: " ", with: "") == words.replacingOccurrences(of: " ", with: ""), "\(said)")
            expect(said.allSatisfy { !$0.contains("\u{FFFD}") && $0.count == $0.filter { $0 == "👍🏽" || $0.isASCII }.count }, "\(said)")
            if words.contains("{{") { expectEqual(props(h, prompt)?.names.filter { $0 != "C" }, ["change"]) }
            h.editor.transact { $0.delete([prompt]) }
        }
    },
])
