import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import TestKit

// Shapes drawn for the distance they are seen from (`registrar.mergesShapes`): what a plugin leaves out isn't drawn, hit or read out as
// itself, but for the marked ones, drawn in their own places; what it draws for several is painted just over the container it runs across,
// under whatever the board paints over that, and is heard as one.

/// What a test outlines, dims and marks.
@MainActor private final class Marked {
    var outlines = Outlines()
    var drawnOn: Set<ShapeID> = []
}

private let canvas = CGSize(width: 320, height: 240)

/// Boxes and corrals, merged as `merges` says, with a plugin that outlines and marks what `marked` says.
@MainActor private func mergingHarness(_ merges: Merges, _ marked: Marked = Marked(), more: [any CanvasPlugin] = []) throws -> EditorHarness {
    let h = try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin(), MergesPlugin(merges), Contributor(id: "marker") { r in
        r.outlines { _ in marked.outlines }
        r.marksShapes { _, id in marked.drawnOn.contains(id) }
    }] + more)
    h.editor.viewportDidResize(to: canvas)
    return h
}

private let everywhere = CGRect(x: -1000, y: -1000, width: 3000, height: 3000)

@MainActor private func inView(_ h: EditorHarness) -> [ShapeID] { h.editor.paintOrder(in: everywhere).map(\.id) }

private func isRed(_ pixel: [Int]) -> Bool { pixel[0] > 230 && pixel[1] < 40 && pixel[2] < 40 }

/// A session under way that changes `touching`, and hides the outlines if it says so.
private final class Handling {
    let touching: Set<ShapeID>
    let hidesOutlines: Bool
    init(_ touching: Set<ShapeID>, hidesOutlines: Bool = false) {
        self.touching = touching
        self.hidesOutlines = hidesOutlines
    }
}

extension Handling: Session {
    func drag(_ pointer: Pointer, in editor: CanvasEditor) {}
}

/// Outlines, paints on or raises every shape the board shows, asking the board which those are each time.
@MainActor private final class Asking {
    enum Way: CaseIterable { case outlines, paints, raises }

    var way: Way?
    /// What it was told, each time.
    var told: [[ShapeID]] = []

    func shown(in editor: CanvasEditor) -> [ShapeID] {
        let shown = editor.paintOrder(in: everywhere).map(\.id)
        told.append(shown)
        expect(!shown.contains { editor.isMarked($0) }, "none is, as far as it is told")
        return shown
    }
}

extension Asking: ShapePaint {
    func painted(in editor: CanvasEditor) -> Set<ShapeID> { way == .paints ? Set(shown(in: editor)) : [] }
    func paint(_ id: ShapeID, in context: OverlayContext) {}
}

extension Asking: ShapeRaising {
    func raised(in editor: CanvasEditor) -> [RaisedShape] {
        way == .raises ? shown(in: editor).map { RaisedShape($0, through: .identity, settled: .zero, risen: 1) } : []
    }

    func drawShadows(of shapes: [RaisedShape], in context: OverlayContext) {}
}

@MainActor let mergingTests = Suite("Shapes merged for the distance they are seen from", [
    test("a shape left out isn't among the shapes in view, drawn or hit; `everyShape` has it, and it is back when nothing merges") {
        let merges = Merges(), h = try mergingHarness(merges)
        let a = h.add(Box(CGRect(x: 20, y: 20, width: 80, height: 60))), b = h.add(Box(CGRect(x: 160, y: 20, width: 80, height: 60)))
        let whole = renderBitmap(h.editor, size: canvas)
        merges.leftOut = [a]
        expectEqual(inView(h), [b])
        expectEqual(h.editor.everyShape(in: everywhere).map(\.id), [a, b])
        expect(h.editor.isLeftOut(a) && !h.editor.isLeftOut(b))
        expectEqual(h.editor.shape(at: CGPoint(x: 60, y: 50)), nil)
        expectEqual(h.editor.shape(at: CGPoint(x: 200, y: 50)), b)
        let drawn = renderBitmap(h.editor, size: canvas), ground = pixel(whole, at: CGPoint(x: 130, y: 200))
        expectEqual(pixel(drawn, at: CGPoint(x: 60, y: 50)), ground)
        expectEqual(changedPixels(whole, drawn, in: CGRect(x: 130, y: 0, width: 190, height: 240)), 0, "the other as it was")
        merges.isOff = true
        expectEqual(inView(h), [a, b])
        expectEqual(changedPixels(whole, renderBitmap(h.editor, size: canvas), in: CGRect(origin: .zero, size: canvas)), 0)
    },
    test("a marked shape is drawn as itself, in its own place: outlined whichever way, kept by a dim, edited, handled, or drawn on") {
        let merges = Merges(), marked = Marked(), h = try mergingHarness(merges, marked)
        let ids = (0..<3).map { h.add(Box(CGRect(x: 20 + CGFloat($0) * 90, y: 20, width: 80, height: 60))) }
        merges.leftOut = [ids[0], ids[1]]
        expectEqual(inView(h), [ids[2]])
        let marks: [(String, Outlines)] = [
            ("in full", Outlines(shapes: [ids[1]])), ("faintly", Outlines(faintShapes: [ids[1]])),
            ("in a color", Outlines(tinted: [TintedOutlines(color: .red, shapes: [ids[1]])])), ("kept by a dim", Outlines(dim: Dimming(focus: [ids[1]: 0.4]))),
            ("among many", Outlines(shapes: (0..<40).map { _ in ShapeID() } + [ids[1]])),
        ]
        for (how, outlines) in marks {
            marked.outlines = outlines
            expectEqual(inView(h), [ids[1], ids[2]], "outlined \(how)")
            expect(h.editor.isMarked(ids[1]) && !h.editor.isMarked(ids[0]), "outlined \(how)")
        }
        marked.outlines = Outlines()
        marked.drawnOn = [ids[1]]
        expectEqual(inView(h), [ids[1], ids[2]], "a plugin draws something on it")
        marked.drawnOn = []
        h.editor.hintedShapeID = ids[1]
        expectEqual(inView(h), [ids[1], ids[2]], "the hint")
        h.editor.hintedShapeID = nil
        h.editor.session = Handling([ids[1]])
        expectEqual(inView(h), [ids[1], ids[2]], "changed by the session under way")
        marked.outlines = Outlines(shapes: [ids[0]])
        h.editor.session = Handling([], hidesOutlines: true)
        expectEqual(inView(h), [ids[0], ids[2]], "a session that hides the outlines leaves what they mark marked")
        h.editor.session = nil
        marked.outlines = Outlines()
        expectEqual(inView(h), [ids[2]])
    },
    test("a frame draws a marked shape where the board's order has it, over a line and under a card in front") {
        let merges = Merges(), marked = Marked(), h = try mergingHarness(merges, marked)
        let lit = h.add(Box(CGRect(x: 40, y: 60, width: 120, height: 60))), front = h.add(Corral(CGRect(x: 120, y: 40, width: 120, height: 100)))
        merges.merge([Merges.Line([lit], from: CGPoint(x: 0, y: 90), to: CGPoint(x: 320, y: 90))])
        var drawn = renderBitmap(h.editor, size: canvas)
        expect(isRed(pixel(drawn, at: CGPoint(x: 80, y: 90))), "left out: the line alone")
        marked.outlines = Outlines(shapes: [lit])
        drawn = renderBitmap(h.editor, size: canvas)
        expect(!isRed(pixel(drawn, at: CGPoint(x: 80, y: 90))), "marked: itself, over the line")
        expect(isRed(pixel(drawn, at: CGPoint(x: 20, y: 90))), "which is still there")
        let corral = pixel(drawn, at: CGPoint(x: 220, y: 120))
        expectEqual(pixel(drawn, at: CGPoint(x: 150, y: 100)), corral, "under the card in front of it")
        _ = front
    },
    test("a line is painted over the container it runs across, once it is painted, and under all that is over that: asked of none first, then of each") {
        let merges = Merges(), h = try mergingHarness(merges)
        let back = h.add(Corral(CGRect(x: 20, y: 20, width: 200, height: 200)))
        let held = h.add(Box(CGRect(x: 60, y: 60, width: 60, height: 60)))
        let front = h.add(Corral(CGRect(x: 160, y: 60, width: 120, height: 60)))
        h.editor.put([held], in: back)
        merges.lines = [Merges.Line([ShapeID()], from: CGPoint(x: 0, y: 90), to: CGPoint(x: 320, y: 90), over: back)]
        merges.asked = []
        var drawn = renderBitmap(h.editor, size: canvas)
        expectEqual(merges.asked, [.init(nil), .init(back), .init(front)])
        expect(isRed(pixel(drawn, at: CGPoint(x: 40, y: 90))), "over the container")
        expect(!isRed(pixel(drawn, at: CGPoint(x: 90, y: 90))), "under what it holds")
        expect(!isRed(pixel(drawn, at: CGPoint(x: 200, y: 90))), "and under the container in front")
        merges.lines[0].over = nil
        drawn = renderBitmap(h.editor, size: canvas)
        expect(!isRed(pixel(drawn, at: CGPoint(x: 40, y: 90))), "over none: under every shape")
        expect(isRed(pixel(drawn, at: CGPoint(x: 300, y: 90))))
        merges.isOff = true
        merges.asked = []
        _ = renderBitmap(h.editor, size: canvas)
        expectEqual(merges.asked, [], "asked nothing while nothing merges")
    },
    test("while the board is dimmed the lines are as quiet as the rest, over every container and under every card") {
        let merges = Merges(), marked = Marked(), h = try mergingHarness(merges, marked)
        let one = h.add(Corral(CGRect(x: 20, y: 20, width: 100, height: 100))), kept = h.add(Corral(CGRect(x: 140, y: 20, width: 100, height: 100)))
        marked.outlines = Outlines(dim: Dimming(focus: [kept: 1]))
        merges.asked = []
        _ = renderBitmap(h.editor, size: canvas)
        expectEqual(merges.asked, [.init(nil, 0.45), .init(one, 0.45), .init(kept, 0.45)])
    },
    test("a point is a marked shape's only where no other shape is: lit under the pointer, it takes nothing from the card there") {
        let merges = Merges(), marked = Marked(), h = try mergingHarness(merges, marked)
        let card = h.add(Box(CGRect(x: 20, y: 20, width: 100, height: 100))), lit = h.add(Box(CGRect(x: 80, y: 20, width: 100, height: 100)))
        expectEqual(h.editor.shape(at: CGPoint(x: 100, y: 60)), lit, "in front")
        merges.leftOut = [lit]
        marked.outlines = Outlines(shapes: [lit])
        expectEqual(h.editor.shape(at: CGPoint(x: 100, y: 60)), card)
        expectEqual(h.editor.shape(at: CGPoint(x: 160, y: 60)), lit)
    },
    test("a line is found by a point, a rect and each of its shapes, and outlined along its way without marking them") {
        let merges = Merges(), marked = Marked(), h = try mergingHarness(merges, marked)
        let ids = (0..<2).map { h.add(Box(CGRect(x: 20 + CGFloat($0) * 200, y: 20, width: 60, height: 40))) }
        merges.merge([Merges.Line(ids, from: CGPoint(x: 40, y: 160), to: CGPoint(x: 280, y: 160), title: "Two boxes")])
        let line = try require(h.editor.mergedShapes(at: CGPoint(x: 160, y: 163)))
        expectEqual(line.shapes, ids)
        expectEqual(h.editor.mergedShapes(for: ids[1])?.shapes, ids)
        expectEqual(h.editor.mergedShapes(in: CGRect(x: 100, y: 100, width: 50, height: 100)).map(\.shapes), [ids])
        expectEqual(line.title, "Two boxes")
        expectEqual(h.editor.mergedShapes(at: CGPoint(x: 160, y: 190)), nil)
        expectEqual(h.editor.mergedShapes(in: CGRect(x: 0, y: 0, width: 300, height: 100)), [])
        let plain = renderBitmap(h.editor, size: canvas)
        marked.outlines = Outlines(faintMerged: [line])
        let outlined = renderBitmap(h.editor, size: canvas)
        expect(changedPixels(plain, outlined, in: CGRect(x: 40, y: 150, width: 240, height: 20)) > 400, "along the whole of it")
        expectEqual(changedPixels(plain, outlined, in: CGRect(x: 0, y: 0, width: 320, height: 140)), 0, "and nowhere else")
        expectEqual(inView(h), [], "its shapes are still left out")
    },
    test("VoiceOver has one element for a line, by the first of its shapes that isn't drawn as itself, and none for the rest of what is left out") {
        let merges = Merges(), marked = Marked(), h = try mergingHarness(merges, marked)
        let ids = (0..<4).map { h.add(Box(CGRect(x: 10 + CGFloat($0) * 70, y: 20, width: 60, height: 40))) }
        merges.merge([Merges.Line([ids[0], ids[1]], from: CGPoint(x: 40, y: 160), to: CGPoint(x: 280, y: 160), title: "Two boxes")])
        merges.leftOut.insert(ids[2])
        expectEqual(Set(h.editor.accessibleShapes(limit: 100)), [ids[0], ids[3]])
        expectEqual(h.editor.mergedShapes(spokenBy: ids[0])?.title, "Two boxes")
        expectEqual(h.editor.mergedShapes(spokenBy: ids[3]), nil)
        marked.outlines = Outlines(shapes: [ids[0]])
        expectEqual(Set(h.editor.accessibleShapes(limit: 100)), [ids[0], ids[1], ids[3]], "one selected is itself, and the line goes by the next")
        expectEqual(h.editor.mergedShapes(spokenBy: ids[0]), nil)
        expectEqual(h.editor.mergedShapes(spokenBy: ids[1])?.shapes, [ids[0], ids[1]])
        h.editor.camera = Camera(origin: CGPoint(x: 0, y: 400), zoom: 1)
        expectEqual(h.editor.accessibleShapes(limit: 100), [], "out of view")
    },
    test("what overlays draw of a shape that fades goes with it there, and one that is marked is whole") {
        let merges = Merges(), marked = Marked(), probe = OpacityProbe()
        let h = try mergingHarness(merges, marked, more: [Contributor(id: "probe") { $0.overlay(OpacityOverlay(probe: probe)) }])
        let ids = (0..<2).map { h.add(Box(CGRect(x: 20 + CGFloat($0) * 100, y: 20, width: 60, height: 40))) }
        probe.shapes = ids
        merges.opacities = [ids[0]: 0.25]
        _ = renderBitmap(h.editor, size: canvas)
        expectEqual(probe.opacities, [ids[0]: 0.25, ids[1]: 1])
        marked.outlines = Outlines(shapes: [ids[0]])
        _ = renderBitmap(h.editor, size: canvas)
        expectEqual(probe.opacities, [ids[0]: 1, ids[1]: 1])
    },
    test("a plugin that asks what the board shows to say what it draws on is answered as if nothing were marked, in a frame and out of one") {
        let merges = Merges(), marked = Marked(), asking = Asking()
        let h = try mergingHarness(merges, marked, more: [Contributor(id: "asking") { r in
            r.outlines { asking.way == .outlines ? Outlines(shapes: asking.shown(in: $0)) : Outlines() }
            r.shapePaint(asking)
            r.raisesShapes(asking)
        }])
        let a = h.add(Box(CGRect(x: 20, y: 20, width: 80, height: 60))), b = h.add(Box(CGRect(x: 160, y: 20, width: 80, height: 60)))
        merges.leftOut = [a]
        marked.drawnOn = [a]
        for way in Asking.Way.allCases {
            asking.way = way
            asking.told = []
            expectEqual(inView(h), [a, b], "\(way)")
            expect(h.editor.isMarked(a), "\(way)")
            _ = renderBitmap(h.editor, size: canvas)
            expect(!asking.told.isEmpty && asking.told.allSatisfy { $0 == [b] }, "\(way): \(asking.told)")
        }
    },
    test("a picture of some of the board's shapes draws them as they are") {
        let merges = Merges(), h = try mergingHarness(merges)
        let a = h.add(Box(CGRect(x: 20, y: 20, width: 80, height: 60))), b = h.add(Box(CGRect(x: 160, y: 20, width: 80, height: 60)))
        merges.merge([Merges.Line([a, b], from: CGPoint(x: 0, y: 200), to: CGPoint(x: 320, y: 200))])
        expectEqual(inView(h), [])
        h.editor.drawnShapes = [a]
        expectEqual(inView(h), [a])
        expect(!isRed(pixel(renderBitmap(h.editor, size: canvas), at: CGPoint(x: 160, y: 200))), "with no line")
    },
    test("one plugin says how a board's shapes are merged, and the report names it") {
        let registry = try Registry(plugins: [FixturesPlugin(), MergesPlugin(Merges())])
        expect(registry.report.contains("merges shapes"), registry.report)
        do {
            _ = try Registry(plugins: [FixturesPlugin(), MergesPlugin(Merges()), Contributor(id: "another") { $0.mergesShapes { _ in nil } }])
            expect(false, "refused")
        } catch {
            expect("\(error)".contains("how shapes are merged"), "\(error)")
        }
    },
])

/// How strong an overlay is told the shapes it asks of are, at their middles, as a frame draws.
@MainActor private final class OpacityProbe {
    var shapes: [ShapeID] = []
    var opacities: [ShapeID: CGFloat] = [:]
}

private struct OpacityOverlay: CanvasOverlay {
    let probe: OpacityProbe
    var space: OverlaySpace { .world }
    func draw(in context: OverlayContext) {
        for id in probe.shapes { probe.opacities[id] = context.opacity(of: id, at: context.shapes.frame(of: id)?.center ?? .zero) }
    }
}
