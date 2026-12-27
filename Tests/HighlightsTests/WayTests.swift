import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import Highlights
import TestKit

// The view on its way to something far off, read off a picture of the canvas: the view left goes out on one side as the one ahead comes in
// on the other, with nothing between them but canvas; with less motion it fades where it is.

@MainActor private let dark = NSAppearance(named: .darkAqua)!

/// Two views' worth of white cards on dark canvas, in an editor something draws: "here" in the middle of the first view, a wide one over its
/// right edge and one near its top left corner; "far" four views to the right.
@MainActor private func crossing(reducesMotion: Bool = false) throws -> (h: EditorHarness, far: ShapeID) {
    let far = ShapeID()
    let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [
        leaf("here", at: CGPoint(x: 400, y: 300)), leaf("edge", at: CGPoint(x: 700, y: 500), size: CGSize(width: 400, height: 100)),
        leaf("corner", at: CGPoint(x: 60, y: 60)), leaf("far", at: CGPoint(x: 4400, y: 300), id: far),
    ])), reducesMotion: reducesMotion)
    h.editor.viewDisplay = { ViewDisplay(pixelsPerPoint: 1, appearance: dark) }
    return (h, far)
}

/// How light the canvas is at points of the view, 0 to 255.
@MainActor private func light(_ h: EditorHarness, _ points: [CGPoint]) -> [Int] {
    let rep = renderBitmap(h.editor, size: view, scale: 1, dark: true)
    return points.map { point in
        let color = pixel(rep, at: point, scale: 1)
        expectEqual(color[3], 255, "a hole at \(point)")
        return color[0]
    }
}

@MainActor let wayTests = Suite("Highlights: the way there", [
    test("to something far off the view left slides out by one side as the one ahead comes in by the other, softly, with canvas between") {
        let (h, far) = try crossing()
        h.show(far)
        // Of the four views between, all but about one is folded away: a whole number of the canvas's dots.
        let whole = 4000 - (3000 / CanvasEditor.dotSpacing).rounded(.down) * CanvasEditor.dotSpacing
        h.play(16)
        expect(h.editor.cameraTarget.origin.x - h.editor.camera.origin.x <= whole)
        var isMidway = false
        for _ in 0..<30 {
            h.play(16)
            // How far the view left has gone, and how far the one ahead has to come.
            let ahead = h.editor.cameraTarget.origin.x - h.editor.camera.origin.x, gone = whole - ahead
            guard (420...580).contains(gone) else { continue }
            isMidway = true
            let left = view.width - gone, canvas = light(h, [CGPoint(x: left + 30, y: 200)])[0]
            expect(canvas < 60, "\(canvas)")
            // Each view's own card, where that view is now.
            let cards = light(h, [CGPoint(x: 595 - gone, y: 350), CGPoint(x: 405 + ahead, y: 350)])
            expect(cards.allSatisfy { $0 > 240 }, "\(cards)")
            // The card over the edge it leaves by is whole further in, and gone by the edge, with no line where it ends.
            let edge = light(h, stride(from: CGFloat(10), through: 290, by: 5).map { CGPoint(x: left - $0, y: 550) }).reversed().map { $0 }
            expect(edge.first! > 240, "\(edge)")
            expect(edge.last! < canvas + 25, "\(edge)")
            expect(zip(edge, edge.dropFirst()).allSatisfy { $0 + 1 >= $1 && $0 - $1 < 20 }, "it falls away evenly: \(edge)")
        }
        expect(isMidway)
        h.play(600)
        expectEqual(h.editor.camera, h.editor.cameraTarget)
        // The view is the new one alone.
        let after = light(h, [CGPoint(x: 160, y: 110), CGPoint(x: 405, y: 350), CGPoint(x: 850, y: 550)])
        expect(after[1] > 240 && after[0] < 60 && after[2] < 60, "\(after)")
    },
    test("with less motion the view is there at once, and the one left fades out over it") {
        let (h, far) = try crossing(reducesMotion: true)
        let corner = CGPoint(x: 160, y: 110)
        let before = light(h, [corner])[0]
        h.show(far)
        expectEqual(h.editor.camera, h.editor.cameraTarget)
        var seen = light(h, [corner])
        for _ in 0..<13 {
            h.play(16)
            seen += light(h, [corner])
        }
        expect(seen[0] >= before - 6, "\(seen)")
        expect(seen.contains { (90...190).contains($0) }, "\(seen)")
        expect(zip(seen, seen.dropFirst()).allSatisfy { $0 + 2 >= $1 }, "\(seen)")
        expect(seen.last! < 60, "\(seen)")
    },
])
