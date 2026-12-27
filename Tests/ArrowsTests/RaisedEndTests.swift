import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import TestKit

// An arrow at a card that is up off the board (`ShapeRaising`): a head the card's edge would cut fades as the card comes up, and the line
// goes in under it.

/// Raises one shape, `out` further each way, casting nothing.
@MainActor private final class Raises {
    var shape: ShapeID?
    var out: CGFloat = 0
    var risen: CGFloat = 1
}

extension Raises: ShapeRaising {
    func raised(in editor: CanvasEditor) -> [RaisedShape] {
        guard let shape, let bounds = editor.shapeContext.geometry(of: shape)?.bounds else { return [] }
        let up = CGAffineTransform(translationX: bounds.midX, y: bounds.midY).scaledBy(x: 1 + 2 * out / bounds.width, y: 1 + 2 * out / bounds.height)
            .translatedBy(x: -bounds.midX, y: -bounds.midY)
        return [RaisedShape(shape, through: up, settled: bounds.applying(up), risen: risen)]
    }

    func drawShadows(of shapes: [RaisedShape], in context: OverlayContext) {}
}

private let canvas = CGSize(width: 480, height: 400)

@MainActor let raisedEndTests = Suite("Arrows at a raised card", [
    test("a head the card's edge would cut fades as it comes up, zoomed in and out, and the line stays") {
        for zoom: CGFloat in [1, 0.3] {
            let raises = Raises(), h = try EditorHarness(plugins: arrowsPlugins(more: [Contributor(id: "raises") { $0.raisesShapes(raises) }]))
            let card = h.add(Box(CGRect(x: 100, y: 100, width: 200, height: 200)))
            // In from below on the right, so one wing of its head is out from under the card and the other isn't.
            let arrow = Arrow(start: .free(CGPoint(x: 440, y: 340)), end: .bound(ArrowBinding(shapeID: card, normalizedAnchor: CGPoint(x: 0.5, y: 0.5),
                                                                                                         isPrecise: false, isExact: false)), endArrowhead: true)
            let id = h.add(arrow)
            h.editor.camera = Camera(origin: .zero, zoom: zoom)
            let tip = try require(h.editor.arrowGeometry(of: id)).visiblePoint(at: .end)
            let near = h.editor.camera.toView(CGRect(x: tip.x, y: tip.y, width: 0, height: 0).insetBy(dx: -30, dy: -30))
            @MainActor func picture(_ risen: CGFloat, head: Bool) throws -> NSBitmapImageRep {
                raises.risen = risen
                h.editor.transact("Head") { $0.update(id, as: Arrow.self) { $0.props.endArrowhead = head } }
                return renderBitmap(h.editor, size: canvas, scale: 2)
            }
            // Up, its edge is past the tip, where the arrow stops short of the card, and short of the wing.
            let edge = tip.x + 6
            raises.out = edge - 300
            // How much of the head can be seen: by how much it differs from the arrow with none.
            @MainActor func head(_ risen: CGFloat) throws -> Int { largestDifference(try picture(risen, head: true), try picture(risen, head: false), in: near, scale: 2) }
            let lying = try head(0)
            expect(lying > 90, "at \(zoom) the head shows on the board: \(lying)")
            raises.shape = card
            let up = [try head(0), try head(0.5), try head(1)]
            expect(up[0] > 90 && up[1] < up[0] && up[1] > 10 && up[2] <= 8, "at \(zoom): \(up)")
            // The line goes on to the card's edge.
            let line = pixel(try picture(1, head: true), at: h.editor.camera.toView(CGPoint(x: edge + 3, y: tip.y + 9 * 140 / 240)), scale: 2)
            expect(line[0] < 130, "at \(zoom): \(line)")
        }
    },
])
