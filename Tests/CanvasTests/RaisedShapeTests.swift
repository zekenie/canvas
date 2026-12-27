import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import TestKit

// Shapes drawn up off the board (`ShapeRaising`), read off a picture of the canvas: over everything on it, with what goes with them, and
// nowhere they lie.

/// Raises what a test says, 200 to the right of where it lies; each casts a red square at its corner up there, and has a blue one just under it.
@MainActor private final class Lifts {
    var shapes: [RaisedShape] = []
    var asked = 0
    var cast: [[ShapeID]] = []

    /// All of a shape, up.
    static func up(_ id: ShapeID, _ editor: CanvasEditor, part: CGPath? = nil, opacity: CGFloat = 1) -> RaisedShape {
        let transform = CGAffineTransform(translationX: 200, y: 0)
        return RaisedShape(id, through: transform, settled: editor.shapeContext.geometry(of: id)!.bounds.applying(transform), risen: 1, part: part, opacity: opacity)
    }
}

extension Lifts: ShapeRaising {
    func raised(in editor: CanvasEditor) -> [RaisedShape] {
        asked += 1
        return shapes
    }

    func drawShadows(of shapes: [RaisedShape], in context: OverlayContext) {
        cast.append(shapes.map(\.id))
        for shape in shapes { square(at: corner(shape, context), red, context.cg) }
    }

    func drawUnder(_ shape: RaisedShape, in context: OverlayContext) {
        square(at: corner(shape, context) + CGPoint(x: 0, y: 20), blue, context.cg)
    }

    private func corner(_ shape: RaisedShape, _ context: OverlayContext) -> CGPoint { context.shapes.geometry(of: shape.id)!.bounds.applying(shape.transform).origin }
}

private let red = CGColor(red: 1, green: 0, blue: 0, alpha: 1), blue = CGColor(red: 0, green: 0, blue: 1, alpha: 1), green = CGColor(red: 0, green: 1, blue: 0, alpha: 1)

/// 20 across, half of it left of `point`.
private func square(at point: CGPoint, _ color: CGColor, _ cg: CGContext) {
    cg.setFillColor(color)
    cg.fill(CGRect(x: point.x - 10, y: point.y, width: 20, height: 20))
}

/// A green square on the bottom right corner of each shape it is given, going with a raised one or not, and what it was given each time.
@MainActor private final class Dots {
    let space: OverlaySpace
    let followsRaisedShapes: Bool
    var given: [[ShapeID]] = []

    init(_ space: OverlaySpace, follows: Bool) {
        self.space = space
        followsRaisedShapes = follows
    }
}

extension Dots: CanvasOverlay {
    func draw(in context: OverlayContext) {
        let shapes = context.paintOrder(in: context.visibleRect)
        given.append(shapes.map(\.id))
        for record in shapes {
            let bounds = context.shapes.geometry(of: record.id)!.bounds, corner = CGPoint(x: bounds.maxX, y: bounds.maxY - 20)
            square(at: space == .view ? context.editor.camera.toView(corner) : corner, green, context.cg)
        }
    }
}

/// Outlines the shapes a test names, as a selection does.
@MainActor private final class Ringed {
    var shapes: [ShapeID] = []

    var plugin: Contributor { Contributor(id: "outlined") { [self] registrar in registrar.outlines { _ in Outlines(shapes: self.shapes) } } }
}

/// A box that notes what it is told is raised, of the shape a test names.
@MainActor private final class Told {
    var asks: ShapeID?
    var answers: [CGFloat?] = []
}

private struct Watcher: BoxShapeProps {
    static let kind: ShapeKind = "watcher"
    static let properties = Properties<Watcher> { Property("frame", \.frame).required() }
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
}

extension Watcher {
    init() { self.init(.zero) }
}

private struct WatcherDefinition { let told: Told }
extension WatcherDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Watcher>, in context: RenderContext) {
        if let id = told.asks { told.answers.append(context.raised(id)?.risen) }
    }
}

private let canvas = CGSize(width: 480, height: 240)
private func isRed(_ pixel: [Int]) -> Bool { pixel[0] > 230 && pixel[1] < 40 && pixel[2] < 40 }
private func isBlue(_ pixel: [Int]) -> Bool { pixel[2] > 230 && pixel[0] < 90 && pixel[1] < 90 }
private func isGreen(_ pixel: [Int]) -> Bool { pixel[1] > 230 && pixel[0] < 40 && pixel[2] < 40 }

@MainActor private func board(_ lifts: Lifts, _ more: [any CanvasPlugin] = [], overlays: [Dots] = []) throws -> EditorHarness {
    let h = try EditorHarness(plugins: [FixturesPlugin(), CablesPlugin(), CorralsPlugin(), Contributor(id: "lifts") { registrar in
        registrar.raisesShapes(lifts)
        for overlay in overlays { registrar.overlay(overlay) }
    }] + more)
    h.editor.viewportDidResize(to: canvas)
    return h
}

@MainActor let raisedShapeTests = Suite("Shapes raised off the board", [
    test("one is drawn over everything on the board, where its transform puts it, and not where it lies") {
        let lifts = Lifts(), h = try board(lifts)
        let under = h.add(Box(CGRect(x: 40, y: 40, width: 100, height: 100)))
        _ = h.add(Disc(CGRect(x: 100, y: 40, width: 40, height: 40)))
        let cable = h.add(Cable(from: CGPoint(x: 220, y: 90), to: CGPoint(x: 400, y: 90)))
        let bare = renderBitmap(h.editor, size: canvas)
        expectEqual(lifts.asked, 1, "asked once a frame")
        expectEqual(lifts.cast, [], "and nothing more with nothing up")
        lifts.shapes = [Lifts.up(under, h.editor)]
        let drawn = renderBitmap(h.editor, size: canvas)
        expectEqual(pixel(drawn, at: CGPoint(x: 60, y: 110)), pixel(bare, at: CGPoint(x: 460, y: 200)), "canvas where it lies")
        expectEqual(pixel(drawn, at: CGPoint(x: 280, y: 110)), pixel(bare, at: CGPoint(x: 60, y: 110)), "it is up there")
        expectEqual(pixel(drawn, at: CGPoint(x: 280, y: 90)), pixel(bare, at: CGPoint(x: 60, y: 110)), "over the line, which lies over it on the board")
        expectEqual(pixel(drawn, at: CGPoint(x: 120, y: 60)), pixel(bare, at: CGPoint(x: 120, y: 60)), "what lay over it is where it was")
        expect(isRed(pixel(drawn, at: CGPoint(x: 235, y: 50))) && !isRed(pixel(drawn, at: CGPoint(x: 245, y: 50))), "its shadow is under it")
        expect(isBlue(pixel(drawn, at: CGPoint(x: 235, y: 70))) && !isBlue(pixel(drawn, at: CGPoint(x: 245, y: 70))), "and so is what goes under it")
        // Up together, they keep the order they have, every shadow under all of them.
        lifts.shapes = [Lifts.up(cable, h.editor), Lifts.up(under, h.editor)]
        lifts.cast = []
        _ = renderBitmap(h.editor, size: canvas)
        expectEqual(lifts.cast, [[under, cable]])
        lifts.shapes = []
        expectEqual(differingPixelPositions(renderBitmap(h.editor, size: canvas), bare).count, 0, "down again, the board is as it was")
    },
    test("what a plugin paints on it, its outline and what overlays draw on it go with it; what an overlay draws of its own stays") {
        let lifts = Lifts(), paint = GreenPaint(), outlined = Ringed()
        let follows = Dots(.world, follows: true), view = Dots(.view, follows: true), stays = Dots(.world, follows: false)
        let h = try board(lifts, [Contributor(id: "paint") { $0.shapePaint(paint) }, outlined.plugin], overlays: [follows, view, stays])
        h.zoom(to: 1)
        let up = h.add(Box(CGRect(x: 40, y: 40, width: 100, height: 100)))
        let other = h.add(Box(CGRect(x: 40, y: 170, width: 100, height: 60)))
        lifts.shapes = [Lifts.up(up, h.editor)]
        let plain = renderBitmap(h.editor, size: canvas)
        for dots in [follows, view] { expectEqual(dots.given, [[other], [up]], "the board's, then the one up") }
        expectEqual(stays.given, [[other]], "once, for the board")
        expect(isGreen(pixel(plain, at: CGPoint(x: 345, y: 130))), "past its edge up there")
        expect(!isGreen(pixel(plain, at: CGPoint(x: 145, y: 130))), "and not where it lies")
        expect(isGreen(pixel(plain, at: CGPoint(x: 145, y: 220))), "the other's is where it was")
        paint.shapes = [up]
        expect(isGreen(pixel(renderBitmap(h.editor, size: canvas), at: CGPoint(x: 290, y: 90))))
        paint.shapes = []
        // Its outline is up there and nowhere else.
        outlined.shapes = [up]
        let changed = differingPixelPositions(renderBitmap(h.editor, size: canvas), plain)
        expect(changed.count > 300 && changed.allSatisfy { $0.x >= 236 }, "\(changed.count) \(changed.first.map { "\($0)" } ?? "")")
    },
    test("one that holds shapes comes up as the paper under them: what lies on it and the lines over its edge are drawn over it, in place") {
        let lifts = Lifts(), dots = Dots(.world, follows: true), h = try board(lifts, overlays: [dots])
        let corral = h.add(Corral(CGRect(x: 40, y: 40, width: 200, height: 160)))
        let inside = h.add(Box(CGRect(x: 180, y: 60, width: 40, height: 40)))
        let line = h.add(Cable(from: CGPoint(x: 200, y: 150), to: CGPoint(x: 400, y: 150)))
        let away = h.add(Box(CGRect(x: 300, y: 60, width: 60, height: 40)))
        let bare = renderBitmap(h.editor, size: canvas)
        // Moved 30 to the right: over none of what lies on it, and over the line.
        let transform = CGAffineTransform(translationX: 30, y: 0)
        lifts.shapes = [RaisedShape(corral, through: transform, settled: CGRect(x: 70, y: 40, width: 200, height: 160), risen: 1)]
        dots.given = []
        let drawn = renderBitmap(h.editor, size: canvas)
        expectEqual(dots.given, [[inside, line, away], [corral], [inside, line]], "\(dots.given)")
        expectEqual(pixel(drawn, at: CGPoint(x: 200, y: 80)), pixel(bare, at: CGPoint(x: 200, y: 80)), "what lies on it hasn't moved")
        expectEqual(pixel(drawn, at: CGPoint(x: 255, y: 150)), pixel(bare, at: CGPoint(x: 255, y: 150)), "nor has the line over its edge")
        expectEqual(pixel(drawn, at: CGPoint(x: 255, y: 120)), pixel(bare, at: CGPoint(x: 100, y: 120)), "its paper has")
        expectEqual(pixel(drawn, at: CGPoint(x: 55, y: 120)), pixel(bare, at: CGPoint(x: 20, y: 120)), "and left where it lay")
        // A card on it up too is over all of it.
        lifts.shapes.append(Lifts.up(inside, h.editor))
        lifts.cast = []
        dots.given = []
        _ = renderBitmap(h.editor, size: canvas)
        expectEqual(lifts.cast, [[corral], [inside]], "each kind its own shadows, the paper's first")
        expectEqual(dots.given, [[line, away], [corral], [line], [inside]], "\(dots.given)")
    },
    test("of a part of one only that is drawn up there, the rest nowhere, and its outline stays") {
        let lifts = Lifts(), outlined = Ringed(), h = try board(lifts, [outlined.plugin])
        let id = h.add(Box(CGRect(x: 40, y: 40, width: 100, height: 100)))
        let bare = renderBitmap(h.editor, size: canvas), canvasColor = pixel(bare, at: CGPoint(x: 460, y: 200))
        lifts.shapes = [Lifts.up(id, h.editor, part: CGPath(rect: CGRect(x: 60, y: 60, width: 30, height: 30), transform: nil))]
        let drawn = renderBitmap(h.editor, size: canvas)
        expectEqual(pixel(drawn, at: CGPoint(x: 280, y: 75)), pixel(bare, at: CGPoint(x: 80, y: 75)))
        for point in [CGPoint(x: 320, y: 110), CGPoint(x: 80, y: 75)] { expectEqual(pixel(drawn, at: point), canvasColor, "\(point)") }
        outlined.shapes = [id]
        let changed = differingPixelPositions(renderBitmap(h.editor, size: canvas), drawn)
        expect(changed.count > 300 && changed.allSatisfy { $0.x < 150 }, "\(changed.count)")
    },
    test("one that shows in part is drawn where it lies too, and as one picture up there") {
        let lifts = Lifts(), h = try board(lifts)
        let id = h.add(Box(CGRect(x: 40, y: 40, width: 100, height: 100)))
        let bare = renderBitmap(h.editor, size: canvas), there = CGPoint(x: 300, y: 110), here = CGPoint(x: 100, y: 110)
        lifts.shapes = [Lifts.up(id, h.editor, opacity: 0.5)]
        let drawn = renderBitmap(h.editor, size: canvas)
        expectEqual(pixel(drawn, at: here), pixel(bare, at: here))
        let whole = pixel(bare, at: here)[0], none = pixel(bare, at: there)[0]
        expect(abs(pixel(drawn, at: there)[0] - (whole + none) / 2) <= 3, "\(pixel(drawn, at: there)) between \(whole) and \(none)")
        lifts.shapes = [Lifts.up(id, h.editor, opacity: 0)]
        expectEqual(differingPixelPositions(renderBitmap(h.editor, size: canvas), bare).count, 0)
    },
    test("a render is told how far up a shape is, but not of one that holds shapes, whose lines are drawn over it whole") {
        let lifts = Lifts(), told = Told(), h = try board(lifts, [Contributor(id: "watcher") { $0.shape(WatcherDefinition(told: told)) }])
        let card = h.add(Box(CGRect(x: 40, y: 40, width: 100, height: 100))), corral = h.add(Corral(CGRect(x: 160, y: 40, width: 100, height: 100)))
        _ = h.add(Watcher(CGRect(x: 40, y: 160, width: 40, height: 40)))
        lifts.shapes = [Lifts.up(card, h.editor), Lifts.up(corral, h.editor)]
        for id in [card, corral, ShapeID()] {
            told.asks = id
            _ = renderBitmap(h.editor, size: canvas)
        }
        expectEqual(told.answers, [1, nil, nil])
    },
    test("nothing is hit up there; one that is gone isn't drawn, nor raised while it is edited, as its editing view lies on the board") {
        let lifts = Lifts(), h = try board(lifts, [CardsPlugin()])
        let id = h.add(Card(CGRect(x: 40, y: 40, width: 100, height: 100)))
        @MainActor func cast() -> [[ShapeID]] {
            lifts.cast = []
            _ = renderBitmap(h.editor, size: canvas)
            return lifts.cast
        }
        lifts.shapes = [Lifts.up(id, h.editor)]
        expectEqual(cast(), [[id]])
        expectEqual(h.editor.shape(at: CGPoint(x: 100, y: 100)), id)
        expect(h.editor.shape(at: CGPoint(x: 300, y: 100)) == nil)
        expect(h.editor.beginEditing(id))
        expectEqual(cast(), [])
        h.editor.endEditing()
        expectEqual(cast(), [[id]])
        h.editor.transact("Delete") { $0.delete([id]) }
        expectEqual(cast(), [])
    },
])

/// Fills the shapes a test names in green.
@MainActor private final class GreenPaint {
    var shapes: Set<ShapeID> = []
}

extension GreenPaint: ShapePaint {
    func painted(in editor: CanvasEditor) -> Set<ShapeID> { shapes }
    func paint(_ id: ShapeID, in context: OverlayContext) {
        context.cg.setFillColor(green)
        context.cg.fill(context.shapes.geometry(of: id)!.bounds.insetBy(dx: 20, dy: 20))
    }
}
