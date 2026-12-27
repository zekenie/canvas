import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Find
import Geometry
import Highlights
import TestKit

// The marker, read off a picture of the canvas: where its ink is, and that nothing it lies by is hard to read for it.

private let scale: CGFloat = 2

@MainActor private func picture(_ h: EditorHarness, dark: Bool = false) -> NSBitmapImageRep {
    renderBitmap(h.editor, size: view, scale: scale, dark: dark)
}

/// Every byte of a picture.
private func bytes(_ rep: NSBitmapImageRep) -> [UInt8] { Array(UnsafeBufferPointer(start: rep.bitmapData!, count: rep.bytesPerRow * rep.pixelsHigh)) }

/// Yellow: the marker's ink, and nothing else on these boards.
@MainActor private func isInk(_ rep: NSBitmapImageRep, _ point: CGPoint) -> Bool {
    let color = pixel(rep, at: point, scale: scale)
    return color[0] > 190 && color[1] > 170 && color[2] < 130 && color[3] > 200
}

@MainActor private func isBlack(_ rep: NSBitmapImageRep, _ point: CGPoint) -> Bool { pixel(rep, at: point, scale: scale)[0..<3].allSatisfy { $0 < 60 } }

/// How many of the points of a grid over `rect`, half a view point apart, are ink.
@MainActor private func ink(_ rep: NSBitmapImageRep, in rect: CGRect) -> Int {
    var count = 0
    for y in stride(from: rect.minY, to: rect.maxY, by: 0.5) {
        for x in stride(from: rect.minX, to: rect.maxX, by: 0.5) where isInk(rep, CGPoint(x: x, y: y)) { count += 1 }
    }
    return count
}

@MainActor private func isPaler(_ now: NSBitmapImageRep, _ then: NSBitmapImageRep, at point: CGPoint) -> Int {
    pixel(now, at: point, scale: scale)[0] - pixel(then, at: point, scale: scale)[0]
}

@MainActor let markerTests = Suite("Highlights: the marker", [
    test("a loop goes round a card, on the board, and the card goes a little lighter; once it has gone the picture is as it was") {
        let a = ShapeID()
        for dark in [false, true] {
            let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [roster("orders", at: CGPoint(x: 400, y: 300), rows: ["a", "b", "c"], id: a)])))
            let before = picture(h, dark: dark)
            h.show(a)
            h.play(1500)
            let after = picture(h, dark: dark), card = try h.inView(a)
            for (side, rect) in [("left", CGRect(x: card.minX - 24, y: card.midY - 4, width: 24, height: 8)), ("right", CGRect(x: card.maxX, y: card.midY - 4, width: 24, height: 8)),
                                 ("top", CGRect(x: card.midX - 4, y: card.minY - 24, width: 8, height: 24)), ("foot", CGRect(x: card.midX - 4, y: card.maxY, width: 8, height: 24))] {
                expect(ink(after, in: rect) > 20, "\(side) \(ink(after, in: rect))")
                expect(ink(after, in: rect.insetBy(dx: -30, dy: -30)) < 4000, side)
            }
            expectEqual(ink(after, in: card), 0)
            expect((15...22).contains(isPaler(after, before, at: CGPoint(x: card.midX, y: card.midY))), "\(isPaler(after, before, at: CGPoint(x: card.midX, y: card.midY)))")
            expectEqual(ink(after, in: CGRect(x: 0, y: 0, width: 300, height: 700)), 0)
            h.highlights.dismiss()
            h.play(120)
            expect(ink(picture(h, dark: dark), in: card.insetBy(dx: -30, dy: -30)) > 100, "it goes, not at once")
            h.play(200)
            expect(bytes(picture(h, dark: dark)) == bytes(before))
        }
    },
    test("it is drawn as the view arrives, and is whole within half a second of it") {
        let b = Apart(), h = try highlightHarness(b.file)
        let start = h.scheduler.now
        h.show(b.far)
        while h.editor.camera != h.editor.cameraTarget {
            h.play(16)
            if h.editor.camera != h.editor.cameraTarget, h.scheduler.now - start < .milliseconds(200) { expectEqual(ink(picture(h), in: CGRect(origin: .zero, size: view)), 0) }
        }
        h.play(500)
        let whole = ink(picture(h), in: CGRect(origin: .zero, size: view))
        h.play(1000)
        expect(abs(ink(picture(h), in: CGRect(origin: .zero, size: view)) - whole) < whole / 20)
    },
    test("a line across the loop is drawn over it, and so is a card beside it") {
        let a = ShapeID(), z = ShapeID(), near = ShapeID()
        let file = CanvasFile(root: CanvasDocument(shapes: [leaf("a", at: CGPoint(x: 300, y: 300), id: a), leaf("z", at: CGPoint(x: 700, y: 300), id: z), wire(a, z),
                                                            leaf("near", at: CGPoint(x: 300, y: 408), id: near)]))
        let h = try highlightHarness(file)
        h.show(a)
        h.play(1500)
        let picture = picture(h)
        for x in stride(from: CGFloat(502), to: 560, by: 1) { expect(isBlack(picture, CGPoint(x: x, y: 350)), "\(x)") }
        expect(ink(picture, in: CGRect(x: 500, y: 330, width: 30, height: 15)) > 20)
        expectEqual(ink(picture, in: try h.inView(near)), 0)
    },
    test("words get a swipe that runs past them; they stay black, and the paper round them stays white") {
        let a = ShapeID()
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [leaf("a", at: CGPoint(x: 400, y: 300), says: "one two three", id: a)])))
        h.show(HighlightTarget(a, .words(try require(h.editor.findWords("two", on: a)))))
        h.play(1500)
        let picture = picture(h), words = Leaf.rect(4..<7).offsetBy(dx: 400, dy: 300)
        for character in 0..<3 {
            let middle = words.minX + CGFloat(character) * 8 + 4
            expect(isBlack(picture, CGPoint(x: middle, y: words.midY)), "\(character)")
            expect(isInk(picture, CGPoint(x: middle + 3, y: words.midY)), "\(character)")
        }
        expect(ink(picture, in: words) > 400)
        expectEqual(ink(picture, in: Leaf.rect(0..<3).offsetBy(dx: 400, dy: 300)), 0, "the word before")
        expectEqual(ink(picture, in: Leaf.rect(8..<13).offsetBy(dx: 401, dy: 300)), 0, "the word after")
    },
    test("a row gets a swipe across the card and past both its sides") {
        let a = ShapeID()
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [roster("orders", at: CGPoint(x: 400, y: 300), rows: ["a", "b", "c"], id: a)])))
        let before = picture(h)
        h.show(try h.row("b", of: a))
        h.play(1500)
        let picture = picture(h), card = try h.inView(a), row = CGRect(x: card.minX, y: card.minY + 30, width: card.width, height: 20)
        expect(ink(picture, in: CGRect(x: card.minX - 12, y: row.minY, width: 12, height: 20)) > 60)
        expect(ink(picture, in: CGRect(x: card.maxX, y: row.minY, width: 18, height: 20)) > 100)
        let middle = CGPoint(x: row.midX, y: row.midY)
        expect(pixel(picture, at: middle, scale: scale)[2] < pixel(before, at: middle, scale: scale)[2] / 2, "blue taken out of the gray under it")
        let above = CGPoint(x: row.midX, y: row.minY - 10)
        expectEqual(pixel(picture, at: above, scale: scale), pixel(before, at: above, scale: scale))
    },
    test("an arrow gets ink along both sides, past both ends and round its head; its line is black, on a dark canvas too") {
        let a = ShapeID(), z = ShapeID(), w = ShapeID()
        for dark in [false, true] {
            let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [leaf("a", at: CGPoint(x: 200, y: 300), id: a), leaf("z", at: CGPoint(x: 700, y: 300), id: z),
                                                                                  wire(a, z, id: w)])))
            h.show(w)
            h.play(1500)
            let picture = picture(h, dark: dark)
            for x in stride(from: CGFloat(410), to: 690, by: 10) {
                expect(isBlack(picture, CGPoint(x: x, y: 350)), "\(x)")
                expect(isInk(picture, CGPoint(x: x, y: 345)) && isInk(picture, CGPoint(x: x, y: 355)), "\(x)")
                expect(!isInk(picture, CGPoint(x: x, y: 337)) && !isInk(picture, CGPoint(x: x, y: 363)), "\(x)")
            }
            expect(isInk(picture, CGPoint(x: 688, y: 339.5)) && isBlack(picture, CGPoint(x: 691, y: 343)), "round the head")
        }
    },
    test("in a region the ink lies on the region; a card that only lies over one has its loop on it too; round a region, nothing in it goes lighter") {
        let region = ShapeID(), inside = ShapeID(), over = ShapeID()
        var record = roster("inside", at: CGPoint(x: 260, y: 260), rows: ["a"], id: inside)
        record = record.copy(as: record.id, container: region)
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [
            named(AnyShapeRecord(ShapeRecord(id: region, Corral(CGRect(x: 200, y: 200, width: 600, height: 300)))), "region"), record,
            roster("over", at: CGPoint(x: 560, y: 260), rows: ["a"], id: over),
        ])))
        let before = picture(h)
        for card in [inside, over] {
            h.show(card)
            h.play(1500)
            let box = try h.inView(card), picture = picture(h)
            expect(ink(picture, in: CGRect(x: box.midX - 4, y: box.maxY, width: 8, height: 24)) > 20, "\(card == inside)")
            expect(isPaler(picture, before, at: CGPoint(x: box.midX, y: box.midY)) > 10)
        }
        h.show(region)
        h.play(1500)
        let box = try h.inView(region), after = picture(h), card = try h.inView(inside)
        expect(ink(after, in: CGRect(x: box.minX - 28, y: box.midY - 4, width: 28, height: 8)) > 20)
        expectEqual(ink(after, in: box), 0)
        expectEqual(isPaler(after, before, at: CGPoint(x: card.midX, y: card.midY)), 0)
    },
    test("zoomed far out it is still round the card, a view point or two thick") {
        let b = Apart(), h = try highlightHarness(b.file)
        h.show(b.here)
        h.play(1500)
        h.editor.camera = Camera(origin: CGPoint(x: -1500, y: -1500), zoom: 0.15)
        h.play(100)
        let card = try h.inView(b.here), picture = picture(h)
        expect(ink(picture, in: CGRect(x: card.minX - 24, y: card.midY - 2, width: 24, height: 4)) > 4)
        expect((100...2200).contains(ink(picture, in: card.insetBy(dx: -30, dy: -30))), "\(ink(picture, in: card.insetBy(dx: -30, dy: -30)))")
    },
    test("its words stand by it, over no other card, dark on light and light on dark") {
        let a = ShapeID(), under = ShapeID()
        for dark in [false, true] {
            let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [leaf("a", at: CGPoint(x: 400, y: 300), id: a),
                                                                                  leaf("under", at: CGPoint(x: 400, y: 412), id: under)])))
            let before = picture(h, dark: dark)
            h.show(a, say: "Where the money is added up")
            h.play(1500)
            let picture = picture(h, dark: dark), fill = dark ? 72 : 44, other = try h.inView(under)
            var pill = CGRect.null
            for y in stride(from: CGFloat(100), to: 600, by: 1) {
                for x in stride(from: CGFloat(100), to: 900, by: 1) {
                    let color = pixel(picture, at: CGPoint(x: x, y: y), scale: scale)
                    if abs(color[0] - fill) < 3, abs(color[1] - fill) < 3, abs(color[2] - fill - 2) < 4 { pill = pill.union(CGRect(x: x, y: y, width: 1, height: 1)) }
                }
            }
            expect(pill.width > 150 && pill.width < 260 && pill.height > 20 && pill.height < 26, "\(pill)")
            expect(!pill.intersects(other), "\(pill)")
            expect(pill.insetBy(dx: -40, dy: -40).intersects(try h.inView(a)), "\(pill)")
            for point in [CGPoint(x: other.midX, y: other.midY), CGPoint(x: other.minX + 4, y: other.minY + 4)] {
                expectEqual(pixel(picture, at: point, scale: scale), pixel(before, at: point, scale: scale))
            }
        }
    },
    test("several, one after the other, each in its place; the words by the first") {
        let ids = (0..<4).map { _ in ShapeID() }
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: ids.enumerated().map { leaf("l\($0)", at: CGPoint(x: 100 + CGFloat($0) * 220, y: 300), id: $1, size: CGSize(width: 140, height: 60)) })))
        let cards = try ids.map { try h.inView($0) }
        h.highlights.show(Highlight(ids.map { HighlightTarget($0) }))
        var counts: [Int] = []
        for _ in 0..<12 {
            h.play(64)
            let picture = picture(h)
            counts.append(cards.count { ink(picture, in: CGRect(x: $0.minX - 24, y: $0.midY - 2, width: 24, height: 4)) > 4 })
        }
        expectEqual(counts, counts.sorted(), "\(counts)")
        expect(Set(counts).count >= 3, "one by one: \(counts)")
        expectEqual(counts.last, 4)
    },
    test("with less motion it fades in where it is, whole from the first") {
        let b = Apart(), h = try highlightHarness(b.file, reducesMotion: true)
        h.show(b.here)
        h.play(500)
        let whole = picture(h), card = try h.inView(b.here)
        h.highlights.dismiss()
        h.play(500)
        h.show(b.here)
        h.play(112)
        let half = picture(h)
        for side in [CGPoint(x: card.minX, y: card.midY), CGPoint(x: card.maxX, y: card.midY), CGPoint(x: card.midX, y: card.maxY)] {
            let at = try require(stride(from: -24, to: 24.5, by: 0.5).lazy.map { step in
                side.y == card.maxY ? CGPoint(x: side.x, y: side.y + step) : CGPoint(x: side.x + step, y: side.y)
            }.first { isInk(whole, $0.applying(CGAffineTransform(translationX: 0, y: 0))) && pixel(whole, at: $0, scale: scale)[2] < 20 })
            expect((60...220).contains(pixel(half, at: at, scale: scale)[2]), "\(pixel(half, at: at, scale: scale))")
        }
    },
    test("dark paper with light words on it is turned round under the ink: the words come out dark on yellow") {
        let a = ShapeID(), slab = SlabPlugin()
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(ShapeRecord(id: a, Slab(CGRect(x: 400, y: 300, width: 200, height: 60))))])), more: [slab])
        h.show(HighlightTarget(a, .words(try require(h.editor.findWords("one", on: a)))))
        h.play(1500)
        let picture = picture(h), words = Leaf.rect(0..<3).offsetBy(dx: 400, dy: 300)
        expect(isInk(picture, CGPoint(x: words.minX + 7, y: words.midY)))
        expect(isBlack(picture, CGPoint(x: words.minX + 4, y: words.midY)))
        expect(isBlack(picture, CGPoint(x: 550, y: 350)), "the rest is as it was")
    },
])

/// A black card that says "one" in white, as a leaf says it in black.
private struct Slab: BoxShapeProps {
    static let kind: ShapeKind = "slab"
    static let properties = Properties<Slab> { Property("frame", \.frame).required() }
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
}

extension Slab {
    init() { self.init(.zero) }
}

private struct SlabDefinition {}
extension SlabDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Slab>, in context: RenderContext) {
        context.cg.setFillColor(CGColor(gray: 0, alpha: 1))
        context.cg.fill(shape.frame)
        context.cg.setFillColor(CGColor(gray: 1, alpha: 1))
        for at in 0..<3 {
            let box = Leaf.rect(at..<at + 1).offsetBy(dx: shape.frame.minX, dy: shape.frame.minY)
            context.cg.fill(CGRect(x: box.midX - 1, y: box.minY, width: 2, height: box.height))
        }
    }
}

private struct SlabPlugin: CanvasPlugin {
    var id: PluginID { "slabs" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(SlabDefinition()) { slab in
            slab.findableTexts("says", texts: { _, _ in [FindableText(field: "says", text: "one")] }, rects: { _, _, ranges, _ in ranges.map { [Leaf.rect($0)] } })
        }
    }
}
