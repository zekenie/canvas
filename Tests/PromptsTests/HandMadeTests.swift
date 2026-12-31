import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit

/// The card drawn, with everything it says read, as its board is opened.
@MainActor private func draw(_ h: EditorHarness, _ ids: [ShapeID]) {
    _ = renderBitmap(h.editor, size: CGSize(width: 1000, height: 800))
    for id in ids {
        _ = PromptInWords(id, in: h.editor)
        _ = h.editor.shapeParts(of: id)
    }
}

// What a card can hold that its own buttons never put there: drawn, and drawn again, it stops nothing.
@MainActor let handMadeTests = Suite("A board made by hand, and a card with no room", [
    test("a long blank name beside each problem is drawn on the narrowest card") {
        let h = try promptHarness(), name = "what the change is for and who asked for it"
        for (row, width) in [200, 230, 260, 360].enumerated() {
            let gone = h.memo("x", "Gone", at: CGPoint(x: 2000, y: 0)), empty = h.memo("", "A title", at: CGPoint(x: 2000, y: 200))
            let prompt = h.prompt(MentionText([.text("{{\(name)}} {{\(name) 2}}")]), at: CGPoint(x: CGFloat(row) * 240, y: 0))
            h.editor.transact { tx in
                tx.update(prompt, as: PromptCard.self) { $0.props.frame.size.width = CGFloat(width) }
                tx.put(gone, called: "Gone", in: prompt, at: name)
                tx.put(empty, called: "A title", in: prompt, at: "\(name) 2")
            }
            h.editor.transact { $0.delete([gone]) }
            draw(h, [prompt])
        }
    },
    test("where a name and what's wrong with it don't both fit, the name gives way, and the row's label with it") {
        let name = "what the change is for and who asked for it"
        for said in ["gone", "no words", "no answer yet"] {
            for width in [200, 260, 360, 600] as [CGFloat] {
                let shown = CardPiece.fitted(name, .problem(name, said: said, symbol: "note.text", .missing), width: width)
                expect(shown.value.hasSuffix(said), "\(said) at \(width): \(shown.value)")
                let chip = CardPiece.chip(shown.value, symbol: "note.text", .missing).size.width
                expect(chip <= width - PromptStyle.padding * 2 - shown.label - PromptStyle.pieceGap, "\(said) at \(width) is cut off")
            }
        }
        // With room, both are whole.
        expectEqual(CardPiece.fitted("change", .problem("Old", said: "gone", symbol: nil, .missing), width: 360).value, "Old · gone")
    },
    test("any width a board can hold is drawn") {
        for width in [0, 1, 27, 40, 1e19, 1e300] as [CGFloat] {
            let h = try promptHarness(), it = h.skill(saying: "---\nname: a\ndescription: Say why the change was made, then what it does, and be short about it.\n---\n\nWords {{x}}.\n")
            let prompt = h.prompt("Say {{it}}", at: CGPoint(x: 600, y: 0))
            h.editor.transact { tx in
                for id in [it.skill, it.main, prompt] {
                    guard var record = tx.document[id] else { continue }
                    record.box?.size.width = width
                    tx.update(id) { $0 = record }
                }
            }
            draw(h, [prompt, it.skill, it.main])
            h.editor.promptParts?.runs?.turn(prompt)
            draw(h, [prompt])
        }
    },
    test("a Before that says it parts where no turn could is read, asked and deleted from") {
        for from in [-1, Int.min, Int.max, 7] {
            let desk = try Desk(), prompt = desk.h.prompt("a", at: .zero)
            desk.answer(prompt, "one")
            desk.model.fallback = { _ in .success(ModelResponse(text: "x")) }
            let other = PromptTurn(text: "b")
            @MainActor func part() {
                desk.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.before = PromptBranch(from: from, turns: [other]) } }
                draw(desk.h, [prompt])
            }
            part()
            // Its other side is shown, asked anew, and replied to.
            desk.editor.shapeParts(of: prompt).first { $0.title == "Before" }?.press(desk.editor)
            draw(desk.h, [prompt])
            desk.runs.run(prompt, from: other.id)
            desk.settle()
            part()
            desk.editor.shapeParts(of: prompt).first { $0.title == "Before" }?.press(desk.editor)
            desk.answer(prompt, to: "more", "three")
            part()
            desk.editor.promptParts?.runs?.turn(prompt)
            draw(desk.h, [prompt])
        }
    },
])
