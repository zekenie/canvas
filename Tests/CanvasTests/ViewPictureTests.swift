import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Palette
import TestKit

// What is painted, read back (`Rendering/ViewPicture.swift`): the view as it is now, and what one shape is painted in.

private let canvas = CGSize(width: 200, height: 120)

/// A box in two colors, words' worth of the second on the first, with round corners.
private struct Card: BoxShapeProps {
    static let kind: ShapeKind = "card-in-two-colors"
    static let properties = Properties<Card> {
        Property("frame", \.frame).required()
    }
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
    init() { self.init(.zero) }
}

private struct CardDefinition {}
extension CardDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Card>, in context: RenderContext) {
        context.cg.setFillColor(CGColor(srgbRed: 0.2, green: 0.2, blue: 0.4, alpha: 1))
        context.cg.fill(shape.frame)
        context.cg.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.cg.fill(CGRect(x: shape.frame.minX + 10, y: shape.frame.minY + 8, width: 30, height: 4))
    }
    func indicatorPath(of shape: ShapeRecord<Card>, in context: ShapeContext) -> CGPath {
        CGPath(roundedRect: shape.frame, cornerWidth: 9, cornerHeight: 9, transform: nil)
    }
}

@MainActor let viewPictureTests = Suite("What is painted, read back", [
    test("a picture of the view is what the canvas shows, in its display's pixels; there is none with no view") {
        let h = try EditorHarness(plugins: [FixturesPlugin()])
        h.editor.viewportDidResize(to: canvas)
        _ = h.add(Box(CGRect(x: 20, y: 20, width: 60, height: 40)))
        expect(h.editor.pictureOfView() == nil, "nothing shows the canvas")
        h.editor.viewDisplay = { ViewDisplay(pixelsPerPoint: 2, appearance: NSAppearance(named: .aqua)!) }
        let picture = try require(h.editor.pictureOfView())
        expectEqual([picture.width, picture.height], [400, 240])
        let rep = NSBitmapImageRep(cgImage: picture), drawn = renderBitmap(h.editor, size: canvas, scale: 2)
        // The top of the view is the top of the picture, box and all.
        for point in [CGPoint(x: 50, y: 40), CGPoint(x: 50, y: 100), CGPoint(x: 150, y: 20)] {
            // The picture's pixels have their alpha first.
            let at = CGPoint(x: point.x * 2, y: point.y * 2), a = pixel(rep, at: at, scale: 1).dropFirst(), b = pixel(drawn, at: at, scale: 1).dropLast()
            expect(zip(a, b).allSatisfy { abs($0 - $1) <= 6 }, "at \(point): \(a), \(b)")
        }
        h.editor.viewDisplay = { nil }
        expect(h.editor.pictureOfView() == nil)
    },
    test("a shape's paper is the color most of a part of it is painted in, whatever is over it, and none where it paints nothing") {
        let h = try EditorHarness(plugins: [FixturesPlugin(), Contributor(id: "card") { $0.shape(CardDefinition()) }])
        let card = h.add(Card(CGRect(x: 40, y: 40, width: 100, height: 60)))
        _ = h.add(Box(CGRect(x: 0, y: 0, width: 300, height: 300)))
        let paper = try require(h.editor.paper(of: card, in: CGRect(x: 44, y: 44, width: 80, height: 16)))
        expectEqual(paper.hexString, "#333366", "the paper, not the words")
        expectEqual(h.editor.paper(of: card, in: CGRect(x: 51, y: 49, width: 28, height: 2))?.hexString, "#FFFFFF", "all words, that's all there is")
        expect(h.editor.paper(of: card, in: CGRect(x: 400, y: 400, width: 20, height: 20)) == nil)
        expect(h.editor.paper(of: card, in: .zero) == nil)
        expect(h.editor.paper(of: ShapeID(), in: CGRect(x: 44, y: 44, width: 80, height: 16)) == nil)
    },
    test("how round a shape's outline is, and 0 for one that isn't a rounded box") {
        let h = try EditorHarness(plugins: [FixturesPlugin(), Contributor(id: "card") { $0.shape(CardDefinition()) }])
        let card = h.add(Card(CGRect(x: 40, y: 40, width: 100, height: 60))), box = h.add(Box(CGRect(x: 0, y: 0, width: 30, height: 30)))
        let disc = h.add(Disc(CGRect(x: 0, y: 0, width: 30, height: 30)))
        let round = [card, box, disc].map { h.editor.document[$0].map { h.editor.cornerRadius(of: $0) } }
        expectEqual(round, [9, 0, 0])
    },
])
