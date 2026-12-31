import Canvas
import CanvasTesting
import Connections
import CoreGraphics
import Mentions
import Prompts
import TestKit

@MainActor private func props(_ h: EditorHarness, _ prompt: ShapeID) -> PromptCard? { h.editor.document[prompt]?.typed(as: PromptCard.self)?.props }

@MainActor let promptFillingTests = Suite("Putting a card in a prompt", [
    test("a prompt's names are those between braces, once each as they first come, and none is in code, a line's end or empty") {
        let text = MentionText([.text("A {{ change }} and `{{style}}` "), .mention(ShapeID(), label: "{{not}}"), .text("{{change}} {{ }} {{a\nb}} {{last}}")])
        expectEqual(PromptCard(text: text).names, ["change", "last"])
        // A fenced block is code to its end, one that isn't closed too, and a mention in a span or a block ends neither.
        let fenced = MentionText([.text("{{a}}\n```\n{{b}}\n"), .mention(ShapeID(), label: "c"), .text(" {{c}}\n```\n~~~\n{{d}}\n~~~\n{{e}} `x "),
                                  .mention(ShapeID(), label: "y"), .text(" {{f}}` {{g}}\n```\n{{h}}")])
        expectEqual(PromptCard(text: fenced).names, ["a", "e", "g"])
    },
    test("a card goes in the first empty row, then the next, and then at the end of the words; asked for by name, in that one") {
        let h = try promptHarness(), prompt = h.prompt("{{a}} {{b}}", at: .zero), cards = (0..<4).map { h.memo("x", "C\($0)", at: CGPoint(x: 400 * Double($0 + 1), y: 0)) }
        for (index, card) in cards.prefix(3).enumerated() { expect(h.editor.transact("Fill") { $0.put(card, called: "C\(index)", in: prompt) }) }
        expect(h.editor.transact { $0.put(cards[3], called: "C3", in: prompt, at: "a") })
        expect(h.editor.transact { $0.put(cards[3], called: "C3", in: prompt, at: "a") })
        let made = try require(props(h, prompt))
        expectEqual(made.values(of: "a").map(\.label), ["C0", "C3"], "once, though put in twice")
        expectEqual(made.values(of: "b").map(\.card), [cards[1]])
        expectEqual(made.text.plainText(), "{{a}} {{b}} @C2")
        h.editor.undo()
        h.editor.undo()
        expectEqual(props(h, prompt)?.text.plainText(), "{{a}} {{b}}")
    },
    test("a prompt isn't put in itself, a locked one takes nothing, and one that says nothing yet has the card alone") {
        let h = try promptHarness(), prompt = h.prompt("", at: .zero), card = h.memo("x", "C", at: CGPoint(x: 400, y: 0))
        expect(!h.editor.transact { $0.put(prompt, called: "Me", in: prompt) })
        expect(!h.editor.transact { $0.put(prompt, called: "Me", in: card) })
        expect(h.editor.transact { $0.put(card, called: "C", in: prompt) })
        expectEqual(props(h, prompt)?.text.plainText(), "@C")
        h.editor.transact { $0.update(prompt) { $0[Frozen.self] = true } }
        expect(!h.editor.transact { $0.put(card, called: "C", in: prompt, at: "a") })
    },
])

@MainActor let skillTryTests = Suite("The skills a prompt tries", [
    test("a prompt is joined by an arrow from a skill, on the skill's channel; joined to another it has both, as they stand, and once each") {
        let h = try promptHarness(), a = h.skill("a").skill, b = h.skill("b", at: CGRect(x: 0, y: 1000, width: 520, height: 400))
        let prompt = h.prompt("Ask", at: CGPoint(x: 900, y: 0)), registry = h.editor.registry
        expectEqual(h.editor.skills(triedBy: prompt), [])
        expect(h.editor.transact("Try It") { $0.join(prompt, to: b, by: registry) })
        let first = try require(h.editor.arrows(of: prompt).first)
        expectEqual(h.editor.document[first]?[ChannelProperty.self], SkillTry.id)
        expect(h.editor.transact("Skill") { $0.join(prompt, to: a, by: registry) })
        expectEqual(h.editor.skills(triedBy: prompt), [a, b], "the upper one first, whenever it was joined")
        expect(h.editor.transact("Skill") { $0.join(prompt, to: a, by: registry) })
        expectEqual(h.editor.arrows(of: prompt).count, 2, "the one it has already is as it was")
        h.editor.transact { $0.update(b, as: Skill.self) { $0.props.frame.origin.y = -1000 } }
        expectEqual(h.editor.skills(triedBy: prompt), [b, a])
        h.editor.undo()
        h.editor.transact { $0.delete([first]) }
        expectEqual(h.editor.skills(triedBy: prompt), [a], "its arrow deleted takes it off")
    },
    test("only a skill is tried: a prompt joined to a note, or one that isn't there, keeps what it had") {
        let h = try promptHarness(), a = h.skill("a").skill, prompt = h.prompt("Ask", at: CGPoint(x: 900, y: 0)), memo = h.memo("x", "C", at: CGPoint(x: 1400, y: 0)), registry = h.editor.registry
        h.editor.transact { $0.join(prompt, to: a, by: registry) }
        expect(!h.editor.transact { $0.join(prompt, to: memo, by: registry) })
        expect(!h.editor.transact { $0.join(prompt, to: ShapeID(), by: registry) })
        expectEqual(h.editor.skills(triedBy: prompt), [a])
    },
])
