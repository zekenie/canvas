import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import Prompts
import TestKit

/// A skill's `SKILL.md` typed in, its last two lines selected.
@MainActor private func selecting(on: Bool = true) throws -> (h: EditorHarness, typed: TypedPage, main: ShapeID) {
    let h = try promptHarness(on: on)
    let (_, main) = h.skill(saying: "# Commit\n\n## The trailer\nEnd with these lines:\n- Session:")
    let typed = try TypedPage(h, main)
    let body = try typed.body
    let start = (body.string as NSString).range(of: "## The").location
    body.setSelectedRange(NSRange(location: start + 3, length: (body.string as NSString).length - start - 3))
    return (h, typed, main)
}

@MainActor let pageMoveTests = Suite("Move to New File", [
    test("The lines selected become a file named for their heading, a link left in their place, in one step") {
        let (h, typed, main) = try selecting()
        let body = try typed.body
        let items = h.editor.service(PageHooks.self)?.menuItems.flatMap { $0(body) } ?? []
        expectEqual(items.map(\.title), ["Move to New File"])
        expect(h.editor.canPerform(CanvasCommand("move-to-new-file")))
        h.editor.perform(CanvasCommand("move-to-new-file"))
        expectEqual(typed.source, "# Commit\n\n[the-trailer.md](the-trailer.md)")
        let made = try require(h.links(main).first?.target)
        expectEqual(h.text(made), "## The trailer\nEnd with these lines:\n- Session:\n")
        h.editor.endEditing()
        h.editor.undo()
        expect(h.editor.document[made] == nil)
        expectEqual(h.text(main), "# Commit\n\n## The trailer\nEnd with these lines:\n- Session:")
    },
    test("Lines with no heading name the file by their first words, and nothing is offered with nothing selected or the kit off") {
        let (h, typed, main) = try selecting()
        let body = try typed.body
        body.setSelectedRange(NSRange(location: (body.string as NSString).length - 2, length: 1))
        h.editor.perform(CanvasCommand("move-to-new-file"))
        expectEqual(typed.source, "# Commit\n\n## The trailer\nEnd with these lines:\n[session.md](session.md)")
        expectEqual(h.links(main).count, 1)
        body.setSelectedRange(NSRange(location: 0, length: 0))
        expect(!h.editor.canPerform(CanvasCommand("move-to-new-file")))
        let (off, other, _) = try selecting(on: false)
        expect(!off.editor.canPerform(CanvasCommand("move-to-new-file")))
        expectEqual(off.editor.service(PageHooks.self)?.menuItems.flatMap { $0(try! other.body) }.map(\.title), [])
    },
    test("What the lines pull from the board goes with them") {
        let h = try promptHarness()
        let (_, main) = h.skill(saying: "# Commit\n\n<!--pull:a-->\n")
        h.editor.transact { $0.update(main) { $0[FormulasProperty.self] = ShapeFormulas([PullMarker.slot("a"): KeptFormula(FormulaText("1"))]) } }
        let typed = try TypedPage(h, main)
        let body = try typed.body
        body.setSelectedRange(NSRange(location: (body.string as NSString).length - 2, length: 2))
        h.editor.perform(CanvasCommand("move-to-new-file"))
        let made = try require(h.links(main).first?.target)
        expectEqual(h.editor.document[made]?[FormulasProperty.self].map { Array($0.bySlot.keys) }, [PullMarker.slot("a")])
        expectEqual(h.editor.document[main]?[FormulasProperty.self], nil)
    },
])
