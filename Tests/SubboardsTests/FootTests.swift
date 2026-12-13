@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import Queries
import Selection
import TestKit
import Types

// A card says its values along its foot (`valuesFoot()`, Types'): under the board's small picture, 30 tall, in world units, nothing of it zoomed
// out or where the shape has none to say. What the values say, where each stands and how they are lit are TypesTests'; here, the card.

@MainActor private func footPlugins() -> [any CanvasPlugin] {
    subboardPlugins() + [QueriesPlugin(), FormulasPlugin(), TypeFormulasPlugin(), TypeFormulaElsewherePlugin()]
}

private let canvasSize = CGSize(width: 320, height: 240)
/// The card's foot: 30 tall, inside its border.
private let strip = CGRect(x: cardFrame.minX + 1.5, y: cardFrame.maxY - 1.5 - 30, width: cardFrame.width - 3, height: 30)

@MainActor let footTests = Suite("A card's foot", [
    test("a card with values draws them along its foot, in the card and nowhere else; with none to say, it is the card it was, pixel for pixel") {
        let nest = Nest()
        let h = try EditorHarness(plugins: footPlugins(), file: nest.file(title: "Types"))
        let plain = try EditorHarness(plugins: subboardPlugins(), file: nest.file(title: "Types"))
        let before = renderBitmap(h.editor, size: canvasSize)
        expectEqual(changedPixels(before, renderBitmap(plain.editor, size: canvasSize), in: CGRect(origin: .zero, size: canvasSize)), 0, "no values: as it was")
        h.editor.transact("Values") { $0.update(nest.s) { $0[FieldValuesProperty.self] = FieldValues(["files": .number(133), "lines": .number(28649)]) } }
        let after = renderBitmap(h.editor, size: canvasSize)
        expect(changedPixels(before, after, in: strip) > 200, "its words along the foot")
        let card = cardFrame.insetBy(dx: -4, dy: -4)
        expectEqual(changedPixels(before, after, in: CGRect(origin: .zero, size: canvasSize)) - changedPixels(before, after, in: card), 0, "nothing past the card")
    },
    test("zoomed out, the skeleton says none of them") {
        let nest = Nest()
        let h = try EditorHarness(plugins: footPlugins(), file: nest.file(title: "Types"))
        h.zoom(to: 0.2)
        // The picture of the card's board takes a few frames to build: nothing else is drawn between these.
        for _ in 0..<3 { _ = renderBitmap(h.editor, size: canvasSize) }
        let before = renderBitmap(h.editor, size: canvasSize)
        h.editor.transact("Values") { $0.update(nest.s) { $0[FieldValuesProperty.self] = FieldValues(["files": .number(133)]) } }
        expectEqual(changedPixels(before, renderBitmap(h.editor, size: canvasSize), in: CGRect(origin: .zero, size: canvasSize)), 0)
    },
    test("each value is a part of the card, along its foot, reached by ⌥Tab") {
        let nest = Nest()
        let h = try EditorHarness(plugins: footPlugins(), file: nest.file(title: "Types"))
        h.editor.transact("Values") { $0.update(nest.s) { $0[FieldValuesProperty.self] = FieldValues(["files": .number(133), "lines": .number(28649)]) } }
        h.editor.selection = nest.s
        let parts = h.editor.shapeParts(of: nest.s)
        expectEqual(parts.map(\.title), ["files, 133", "lines, 28,649"])
        expect(parts.allSatisfy { strip.contains($0.rect) }, "along the foot")
    },
])
