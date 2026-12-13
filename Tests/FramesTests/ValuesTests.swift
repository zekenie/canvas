import Adornments
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import DetailPanel
import Foundation
import Frames
import Queries
import Selection
import TestKit
import Titles
import Types

// A frame's tab says its values after its title (Types'; `title tab followers`): in a line, the title never cut for them, and a frame no
// wider for them than for its title. What the words are and where each stands are TypesTests'.

@MainActor private func valueHarness() throws -> EditorHarness {
    let h = try EditorHarness(plugins: framePlugins() + [QueriesPlugin(), FormulasPlugin(), TypeFormulasPlugin(), TypeFormulaElsewherePlugin()])
    h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
    return h
}

@MainActor let frameValueTests = Suite("A frame's values", [
    test("its tab says them after its title; a frame that holds none says its title alone, and zoomed out so does every frame") {
        let h = try valueHarness()
        let sprint = h.addFrame(frameRect, title: "Sprint 12")
        let bare = h.addFrame(frameRect.offsetBy(dx: 0, dy: 400), title: "Backlog")
        h.editor.transact("Values") { $0.update(sprint) { $0[FieldValuesProperty.self] = FieldValues(["capacity": .number(22), "owner": .string("Dana")]) } }
        let tab = try require(h.editor.adornmentFrames(of: sprint).first { $0.adornment == .of(TitleTab.self) })
        expectEqual(tab.label.text, "Sprint 12")
        expectEqual(tab.parts.map(\.spoken), ["capacity, 22", "owner, Dana"])
        expect(tab.rect.maxX <= frameRect.maxX, "inside its edge")
        expectEqual(h.editor.adornmentFrames(of: bare).first?.parts.count, 0)
        h.zoom(to: 0.3)
        expectEqual(h.editor.adornmentFrames(of: sprint).first?.parts.count, 0, "zoomed out, the title alone")
    },
    test("a frame is no wider for its values than for its title: they never count in its least width") {
        let h = try valueHarness()
        let sprint = h.addFrame(frameRect, title: "Sprint 12")
        let record = try require(h.editor.document[sprint])
        let bare = h.editor.adornmentLeastWidth(of: record)
        h.editor.transact("Values") { $0.update(sprint) { $0[FieldValuesProperty.self] = FieldValues(["capacity": .number(22), "owner": .string("Dana")]) } }
        expectEqual(h.editor.adornmentLeastWidth(of: try require(h.editor.document[sprint])), bare)
    },
    test("a frame narrower than its title and values keeps its title whole and says `+n ›` for the rest, which a press opens in the panel") {
        let h = try valueHarness()
        let sprint = h.addFrame(CGRect(x: 100, y: 100, width: 220, height: 200), title: "Sprint 12")
        h.editor.transact("Values") { $0.update(sprint) { $0[FieldValuesProperty.self] = FieldValues(["capacity": .number(22), "owner": .string("Dana"), "stage": .string("review")]) } }
        let tab = try require(h.editor.adornmentFrames(of: sprint).first { $0.adornment == .of(TitleTab.self) })
        let more = try require(tab.parts.last)
        expectEqual(more.isMore, true)
        expectEqual(tab.label.text, "Sprint 12")
        h.editor.selection = nil
        h.click(at: CGPoint(x: more.rect.midX, y: more.rect.midY))
        expectEqual(h.editor.selection, sprint, "the frame selected")
        expectEqual(h.editor.detailPanel?.chosenTab(for: Frame.kind), .of(TypesTab.self), "its panel at its values")
    },
])
