import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Find
import Geometry
import Highlights
import Selection
import TestKit

// Lift, read off a picture of the canvas: what comes up, how far, what it casts, and that the rest of the board is as it was.

private let scale: CGFloat = 2

@MainActor private func picture(_ h: EditorHarness, dark: Bool = false) -> NSBitmapImageRep {
    renderBitmap(h.editor, size: view, scale: scale, dark: dark)
}

private func bytes(_ rep: NSBitmapImageRep) -> [UInt8] { Array(UnsafeBufferPointer(start: rep.bitmapData!, count: rep.bytesPerRow * rep.pixelsHigh)) }

@MainActor private func level(_ rep: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat) -> Int { pixel(rep, at: CGPoint(x: x, y: y), scale: scale)[1] }

extension EditorHarness {
    @discardableResult
    fileprivate func lift(_ targets: HighlightTarget..., say words: String? = nil) -> HighlightState.Outcome {
        highlights.show(Highlight(targets, style: .lift, words: words))
    }

    @discardableResult
    fileprivate func lift(_ shapes: ShapeID..., say words: String? = nil) -> HighlightState.Outcome {
        highlights.show(Highlight(shapes.map { HighlightTarget($0) }, style: .lift, words: words))
    }
}

/// How far past the right edge of a card its paper goes, in view points, along a line across the picture at `y`: read on a dark canvas, where
/// nothing round it is as light.
@MainActor private func reach(_ rep: NSBitmapImageRep, _ card: CGRect, at y: CGFloat? = nil) -> CGFloat {
    let y = y ?? card.midY, paper = level(rep, card.maxX - 4, y)
    var x = card.maxX - 4
    while x < card.maxX + 60, abs(level(rep, x, y) - paper) <= 20 { x += 0.5 }
    return x - card.maxX
}

@MainActor let liftTests = Suite("Highlights: Lift", [
    test("a card comes up: bigger, lighter, over a soft shadow; put down, the picture is as it was, and nothing of it is changed") {
        let a = ShapeID()
        for dark in [false, true] {
            let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [roster("orders", at: CGPoint(x: 400, y: 300), rows: ["a", "b", "c"], id: a)])))
            let before = picture(h, dark: dark), card = try h.inView(a), revision = h.editor.revision
            h.lift(a)
            h.play(1500)
            let after = picture(h, dark: dark)
            if dark { expect(abs(reach(after, card) - 8) <= 1, "8 view points out at each end: \(reach(after, card))") }
            expect(level(after, card.midX, card.minY + 45) - level(before, card.midX, card.minY + 45) >= 10, "its paper is lighter")
            let under = CGPoint(x: card.midX, y: card.maxY + 16)
            expect(level(after, under.x, under.y) < level(before, under.x, under.y) - (dark ? 8 : 20), "\(level(after, under.x, under.y)) of \(level(before, under.x, under.y))")
            expectEqual(level(after, 40, 40), level(before, 40, 40), "nothing is dimmed far from it")
            expect(try h.inView(a) == card)
            expectEqual(h.editor.revision, revision)
            h.highlights.dismiss()
            h.play(400)
            expect(bytes(picture(h, dark: dark)) == bytes(before))
        }
    },
    test("it jumps once: over where it is held 200 ms on, then down to it and still, and no frame is asked for after that") {
        let a = ShapeID()
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [roster("orders", at: CGPoint(x: 400, y: 300), rows: ["a", "b", "c"], id: a)])))
        let card = try h.inView(a)
        h.lift(a)
        var out: [CGFloat] = []
        for _ in 0..<50 {
            h.play(16)
            out.append(reach(picture(h, dark: true), card))
        }
        let top = try require(out.max()), at = try require(out.firstIndex(of: top)) * 16 + 16
        expect(top > 12 && top < 15.5, "\(top)")
        expect((150...260).contains(at), "\(at)")
        expect(abs(out[49] - 8) < 1, "\(out[49])")
        expect(out[0..<(at / 16)].allSatisfy { $0 <= top } && zip(out, out.dropFirst()).prefix(at / 16 - 1).allSatisfy { $0 <= $1 + 0.5 }, "\(out)")
        expect(out.dropFirst(at / 16).allSatisfy { $0 >= 7 }, "no swing below: \(out)")
        let still = bytes(picture(h))
        h.play(2000)
        expect(bytes(picture(h)) == still)
    },
    test("a row: the whole card comes up, that row goes white and the rest of it quiet") {
        let a = ShapeID()
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [roster("orders", at: CGPoint(x: 400, y: 300), rows: ["a", "b", "c"], id: a)])))
        let card = try h.inView(a), before = picture(h, dark: true)
        h.lift(try h.row("b", of: a))
        h.play(1500)
        let after = picture(h, dark: true), k = 1 + 16 / max(card.width, card.height)
        /// Where a point of the card is while it is up.
        @MainActor func up(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: card.midX + (x - card.midX) * k, y: card.midY + (y - card.midY) * k - 2) }
        expect(abs(reach(after, card, at: up(0, card.minY + 40).y) - 8) <= 1, "\(reach(after, card, at: up(0, card.minY + 40).y))")
        let row = up(card.minX + 150, card.minY + 40), above = up(card.minX + 150, card.minY + 20)
        expect(level(after, row.x, row.y) > level(before, card.minX + 150, card.minY + 40) + 10, "\(level(after, row.x, row.y))")
        expect(level(after, above.x, above.y) < level(after, row.x, row.y) - 8, "\(level(after, above.x, above.y))")
    },
    test("words: their band goes white, the whole card up") {
        let a = ShapeID()
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [leaf("a", at: CGPoint(x: 400, y: 300), says: "one two three", id: a)])))
        let card = try h.inView(a), k = 1 + 16 / max(card.width, card.height)
        h.lift(HighlightTarget(a, .words(try require(h.editor.findWords("two", on: a)))))
        h.play(1500)
        let after = picture(h)
        /// How dark a letter of what it says is.
        @MainActor func ink(_ at: Int) -> Int {
            let box = Leaf.rect(at..<at + 1)
            return level(after, card.midX + (400 + box.midX - card.midX) * k, card.midY + (300 + box.midY - card.midY) * k - 2)
        }
        expect(ink(4) < 30, "\(ink(4))")
        expect(ink(0) > 100 && ink(9) > 100, "half way to the paper: \(ink(0)) \(ink(9))")
    },
    test("of a region only the paper comes up: what lies on it stays where it is") {
        let region = ShapeID(), inside = ShapeID()
        var record = roster("inside", at: CGPoint(x: 300, y: 260), rows: ["a"], id: inside)
        record = record.copy(as: record.id, container: region)
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [
            named(AnyShapeRecord(ShapeRecord(id: region, Corral(CGRect(x: 200, y: 200, width: 600, height: 300)))), "region"), record,
        ])))
        let before = picture(h), card = try h.inView(inside), edge = try h.inView(region)
        h.lift(region)
        h.play(1500)
        let after = picture(h)
        for y in stride(from: card.minY + 2, to: card.maxY - 2, by: 3) {
            for x in stride(from: card.minX + 2, to: card.maxX - 2, by: 5) { expect(abs(level(after, x, y) - level(before, x, y)) <= 1, "\(x) \(y)") }
        }
        expect(abs(level(after, edge.maxX + 5, edge.midY) - level(after, edge.maxX - 20, edge.midY)) < 6, "its paper reaches past its edge")
        expect(level(before, edge.maxX + 5, edge.midY) != level(after, edge.maxX + 5, edge.midY))
    },
    test("an arrow: its line comes up wide and black over the cards it runs by, white on a dark canvas, and isn't drawn where it lies") {
        let a = ShapeID(), z = ShapeID(), w = ShapeID(), over = ShapeID()
        for dark in [false, true] {
            let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [leaf("a", at: CGPoint(x: 100, y: 300), id: a), leaf("z", at: CGPoint(x: 700, y: 300), id: z),
                                                                                  wire(a, z, id: w), leaf("over", at: CGPoint(x: 400, y: 320), id: over, size: CGSize(width: 80, height: 80))])))
            h.lift(w)
            h.play(1500)
            let after = picture(h, dark: dark), line = dark ? 200...255 : 0...40
            for x in stride(from: CGFloat(310), to: 680, by: 10) {
                // 4 wide where it lies, at 350: 8.4 up here, 2.5 up.
                expect(line.contains(level(after, x, 347.5)) && line.contains(level(after, x, 344.5)) && line.contains(level(after, x, 350.5)), "\(x) \(level(after, x, 347.5))")
                expect(!line.contains(level(after, x, 340)) || (400...480).contains(x), "\(x)")
            }
            h.highlights.dismiss()
            h.play(400)
            h.lift(a)
            h.play(1500)
            expect(level(picture(h, dark: dark), 350, 350) < 60, "it is on the board again")
        }
    },
    test("the two bars at an arrow's end stay two as they get wider") {
        let a = ShapeID(), z = ShapeID(), w = ShapeID()
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [leaf("a", at: CGPoint(x: 100, y: 300), id: a), leaf("z", at: CGPoint(x: 700, y: 300), id: z),
                                                                              wire(a, z, bars: true, id: w)])))
        /// How wide each is, along a line through their lower halves: under the arrow's own line at every height.
        @MainActor func bars() -> [CGFloat] {
            let now = picture(h)
            var found: [CGFloat] = [], isIn = false
            for x in stride(from: CGFloat(302), to: 350, by: 0.5) {
                let isDark = level(now, x, 356) < 60
                if isDark { if isIn { found[found.count - 1] += 0.5 } else { found.append(0.5) } }
                isIn = isDark
            }
            return found
        }
        expectEqual(bars().map { $0.rounded() }, [4, 4])
        h.lift(w)
        for _ in 0..<50 {
            h.play(16)
            expectEqual(bars().count, 2)
        }
        expect(bars().allSatisfy { $0 > 6.5 }, "\(bars())")
    },
    test("several come up one after the other, down each column and then the next") {
        let ids = (0..<3).map { _ in ShapeID() }
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [leaf("c", at: CGPoint(x: 650, y: 200), id: ids[2]), leaf("a", at: CGPoint(x: 200, y: 200), id: ids[0]),
                                                                              leaf("b", at: CGPoint(x: 200, y: 400), id: ids[1])])))
        let cards = try ids.map { try h.inView($0) }
        h.lift(ids[2], ids[1], ids[0])
        var began: [Int?] = [nil, nil, nil]
        for frame in 1...30 {
            h.play(16)
            let picture = picture(h, dark: true)
            for i in 0..<3 where began[i] == nil && level(picture, cards[i].maxX + 1.5, cards[i].midY) > 200 { began[i] = frame * 16 }
        }
        let times = try began.map { try require($0) }
        expect((50...90).contains(times[1] - times[0]) && (50...90).contains(times[2] - times[1]), "\(times)")
    },
    test("asked for another row of a card that is up, the card stays up and the white goes over to it") {
        let a = ShapeID()
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [roster("orders", at: CGPoint(x: 400, y: 300), rows: ["a", "b", "c"], id: a)])))
        let card = try h.inView(a)
        h.lift(try h.row("a", of: a))
        h.play(1600)
        h.lift(try h.row("c", of: a))
        for _ in 0..<40 {
            h.play(16)
            expect(reach(picture(h, dark: true), card) >= 7, "it never goes down")
        }
        let after = picture(h), k = 1 + 16 / max(card.width, card.height)
        @MainActor func up(_ y: CGFloat) -> Int { level(after, card.midX + (card.minX + 150 - card.midX) * k, card.midY + (y - card.midY) * k - 2) }
        expect(up(card.minY + 60) > up(card.minY + 20) + 8, "\(up(card.minY + 60)) \(up(card.minY + 20))")
    },
    test("asked for the same arrow again, it stays up and nods, whatever is said") {
        let a = ShapeID(), z = ShapeID(), w = ShapeID()
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [leaf("a", at: CGPoint(x: 100, y: 300), id: a), leaf("z", at: CGPoint(x: 700, y: 300), id: z), wire(a, z, id: w)])))
        /// How high up the view the top of its line is, by 350, where it lies.
        @MainActor func top() -> CGFloat {
            let now = picture(h)
            return 350 - (stride(from: CGFloat(330), to: 350, by: 0.5).first { level(now, 500, $0) < 60 } ?? 350)
        }
        for style in [HighlightStyle.lift, .pointer] {
            h.highlights.show(Highlight([HighlightTarget(w)], style: style, words: "first this"))
            h.play(4000)
            let held = top()
            expect(held >= 5, "\(style): up, \(held)")
            h.highlights.show(Highlight([HighlightTarget(w)], style: style, words: "then this"))
            for step in 0..<60 {
                h.play(16)
                let now = top()
                expect(now >= held - 0.5 && now <= held + 2, "\(style), \(step * 16 + 16): \(now), held at \(held)")
            }
            h.highlights.dismiss()
            h.play(1000)
        }
    },
    test("a card selected stays selected, and its outline and handles go up with it") {
        let a = ShapeID()
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [leaf("a", at: CGPoint(x: 400, y: 300), id: a)])))
        h.editor.selection = a
        let before = picture(h), card = try h.inView(a)
        /// How far right the accent's blue goes in a line across the picture.
        @MainActor func outline(_ rep: NSBitmapImageRep) -> CGFloat {
            var last: CGFloat = 0
            for x in stride(from: card.maxX - 10, to: card.maxX + 40, by: 0.5) {
                let color = pixel(rep, at: CGPoint(x: x, y: card.minY + 20), scale: scale)
                if color[2] > color[0] + 60 { last = x }
            }
            return last
        }
        h.lift(a)
        h.play(1500)
        expectEqual(h.editor.selection, a)
        expect((6...11).contains(outline(picture(h)) - outline(before)), "\(outline(picture(h)) - outline(before))")
    },
    test("words said stand under it, on the board, once it has settled") {
        let a = ShapeID()
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [leaf("a", at: CGPoint(x: 400, y: 300), id: a)])))
        let card = try h.inView(a)
        h.lift(a, say: "This is the one")
        h.play(200)
        /// Their pill, left of its first letter: its corner is under the card's.
        @MainActor func pill() -> Int { level(picture(h), card.minX - 3, card.maxY + 23) }
        expect(pill() > 120, "\(pill())")
        h.play(600)
        expect(pill() < 90, "\(pill())")
    },
    test("with less motion it fades in where it will stay, and nothing grows") {
        let a = ShapeID()
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [roster("orders", at: CGPoint(x: 400, y: 300), rows: ["a", "b", "c"], id: a)])), reducesMotion: true)
        let card = try h.inView(a), before = picture(h, dark: true)
        h.lift(a)
        h.play(96)
        let half = picture(h, dark: true), at = level(half, card.maxX + 5, card.midY)
        expect(at > 60 && at < 200, "\(at)")
        h.play(200)
        let whole = picture(h, dark: true)
        expect(abs(level(whole, card.maxX + 5, card.midY) - level(whole, card.maxX - 4, card.midY)) <= 6, "its paper is whole")
        expect(abs(reach(whole, card) - 8) <= 1)
        h.highlights.dismiss()
        h.play(300)
        expect(bytes(picture(h, dark: true)) == bytes(before))
    },
    test("while its text is edited it lies on the board: no light on it, no shadow under it") {
        let a = ShapeID()
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [leaf("a", at: CGPoint(x: 400, y: 300), id: a)])))
        let card = try h.inView(a)
        h.lift(a)
        h.play(1500)
        expect(reach(picture(h, dark: true), card) >= 7)
        h.editor.beginEditing(a)
        guard h.editor.editingShapeID == a else { return }
        expect(reach(picture(h, dark: true), card) < 2)
    },
])
