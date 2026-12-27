import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import Highlights
import Selection
import TestKit

// Pointer, read off pictures of a dark canvas, where nothing else is its yellow: where its tip is at each moment, what it touches and when,
// and where its words stand. A pointer lying down and to the right of its tip has that at the top left corner of its box.

/// The boxes, in view points, of what is drawn in one color, a box for each heap of it.
@MainActor private func boxes(of color: [Int], in rep: NSBitmapImageRep, near: Int = 6, least: Int = 30) -> [CGRect] {
    let data = rep.bitmapData!, row = rep.bytesPerRow, first = rep.bitmapFormat.contains(.alphaFirst) ? 1 : 0
    var heaps: [(rect: CGRect, count: Int)] = []
    for y in 0..<rep.pixelsHigh {
        for x in 0..<rep.pixelsWide {
            let at = y * row + x * 4 + first
            guard abs(Int(data[at]) - color[0]) <= near, abs(Int(data[at + 1]) - color[1]) <= near, abs(Int(data[at + 2]) - color[2]) <= near else { continue }
            let dot = CGRect(x: x, y: y, width: 1, height: 1)
            if let heap = heaps.lastIndex(where: { $0.rect.insetBy(dx: -7, dy: -7).intersects(dot) }) { heaps[heap] = (heaps[heap].rect.union(dot), heaps[heap].count + 1) }
            else { heaps.append((dot, 1)) }
        }
    }
    var joined: [(rect: CGRect, count: Int)] = []
    for heap in heaps {
        if let at = joined.firstIndex(where: { $0.rect.insetBy(dx: -4, dy: -4).intersects(heap.rect) }) { joined[at] = (joined[at].rect.union(heap.rect), joined[at].count + heap.count) }
        else { joined.append(heap) }
    }
    return joined.filter { $0.count >= least }.map(\.rect)
}

@MainActor private func picture(_ h: EditorHarness) -> NSBitmapImageRep { renderBitmap(h.editor, size: view, dark: true) }

/// The pointers over the board, their boxes; and the pills of words beside one, by their gray.
@MainActor private func darts(_ h: EditorHarness) -> [CGRect] { boxes(of: [255, 214, 10], in: picture(h)) }
@MainActor private func words(_ h: EditorHarness) -> [CGRect] { boxes(of: [90, 90, 95], in: picture(h), near: 3) }

private func bytes(_ rep: NSBitmapImageRep) -> [UInt8] { Array(UnsafeBufferPointer(start: rep.bitmapData!, count: rep.bytesPerRow * rep.pixelsHigh)) }

extension EditorHarness {
    @discardableResult
    fileprivate func point(at targets: [HighlightTarget], say words: String? = nil) -> HighlightState.Outcome {
        highlights.show(Highlight(targets, style: .pointer, words: words))
    }

    @discardableResult
    fileprivate func point(at shapes: ShapeID..., say words: String? = nil) -> HighlightState.Outcome { point(at: shapes.map { HighlightTarget($0) }, say: words) }

    /// Where the label for something out of the view is.
    @MainActor fileprivate func label(_ name: String) throws -> CGRect {
        let found = highlights.labels.first { $0.name == name }
        return try require(found, "no label for \(name)").rect
    }

    /// The furthest that goes at once in so many steps.
    @MainActor fileprivate func furthest(_ name: String, _ steps: Int, _ step: (Int) -> Void) throws -> CGFloat {
        var last = try label(name), most: CGFloat = 0
        for index in 0..<steps {
            step(index)
            play(16)
            let now = try label(name)
            most = max(most, hypot(now.midX - last.midX, now.midY - last.midY))
            last = now
        }
        return most
    }

    /// Which of these cards are up: each is lighter than its paper then.
    @MainActor fileprivate func up(_ cards: [ShapeID], from before: NSBitmapImageRep) throws -> [Bool] {
        let now = picture(self)
        return try cards.map { id in
            let card = try inView(id), at = CGPoint(x: card.midX, y: card.minY + 45)
            return pixel(now, at: at)[1] - pixel(before, at: at)[1] >= 6
        }
    }
}

/// A board of rosters at these places, each of two rows, and what they are.
@MainActor private func rosters(_ places: [CGPoint], more: [AnyShapeRecord] = []) throws -> (EditorHarness, [ShapeID]) {
    let cards = places.enumerated().map { roster("r\($0)", at: $1, rows: ["one", "two"]) }
    return (try highlightHarness(CanvasFile(root: CanvasDocument(shapes: more + cards))), cards.map(\.id))
}

/// How near two points are.
private func isNear(_ a: CGPoint, _ b: CGPoint, _ far: CGFloat = 2.5) -> Bool { hypot(a.x - b.x, a.y - b.y) <= far }

@MainActor let pointerTests = Suite("Highlights: Pointer", [
    test("it flies in, touches the card where that lies, the card comes up under it, and it rests clear of the edge, its words beside it; then all is still") {
        let (h, ids) = try rosters([CGPoint(x: 400, y: 300)]), before = picture(h), card = try h.inView(ids[0])
        h.point(at: ids[0], say: "Every order")
        var path: [CGPoint] = [], rose: Int?
        for at in stride(from: 16, through: 960, by: 16) {
            h.play(16)
            let found = darts(h)
            expect(found.count <= 1, "one pointer at \(at): \(found)")
            if let box = found.first { path.append(box.origin) }
            if rose == nil, try h.up(ids, from: before)[0] { rose = at }
        }
        // 420 points off to its rest takes a hand 435 ms, and it touches 15 later.
        let up = try require(rose)
        expect((450...530).contains(up), "it comes up as it is touched: \(up)")
        let touched = path[path.count - (960 - 450) / 16 - 1]
        expect(isNear(touched, CGPoint(x: card.maxX, y: card.maxY), 16) && touched.x > card.maxX - 14, "touched at its corner: \(touched) of \(card)")
        for (a, b) in zip(path, path.dropFirst()) { expect(isNear(a, b, 60), "no jump: \(a) to \(b)") }
        // Up, it is 8 bigger each side of its width, as much for its height, and 2 higher; and the pointer 7 off its corner.
        let grown = 8 * card.height / card.width, rest = CGPoint(x: card.maxX + 8 + 5, y: card.maxY + grown - 2 + 5), dart = try require(darts(h).first)
        expect(isNear(dart.origin, rest), "\(dart.origin) at \(rest)")
        let said = try require(words(h).first)
        expect(abs(said.minX - (dart.minX + 25)) <= 2 && said.midY > dart.minY + 16 && said.midY < dart.maxY, "\(said) by \(dart)")
        h.play(900)
        let still = bytes(picture(h))
        h.play(2000)
        expect(bytes(picture(h)) == still)
        let redraws = Redraws()
        h.editor.delegate = redraws
        h.play(1000)
        expectEqual(redraws.count, 0, "no frame is asked for")
        h.highlights.dismiss()
        h.play(400)
        expect(bytes(picture(h)) == bytes(before), "gone, the picture is as it was")
    },
    test("asked for one after another, one pointer goes from each to the next, from where it stands, and what it leaves is put down") {
        let (h, ids) = try rosters([CGPoint(x: 150, y: 120), CGPoint(x: 600, y: 420)]), before = picture(h)
        h.point(at: ids[0], say: "First here")
        h.play(2000)
        let from = try require(darts(h).first).origin
        h.point(at: ids[1], say: "then here")
        var last = from
        for step in 0..<60 {
            h.play(16)
            let found = darts(h)
            expectEqual(found.count, 1, "at \(step * 16 + 16)")
            guard let now = found.first?.origin else { continue }
            expect(isNear(last, now, 70), "no jump: \(last) to \(now)")
            last = now
        }
        let card = try h.inView(ids[1])
        expect(isNear(last, CGPoint(x: card.maxX + 13, y: card.maxY + 8), 8), "\(last) by \(card)")
        expectEqual(try h.up(ids, from: before), [false, true])
        expectEqual(words(h).count, 1)
    },
    test("several it touches in the order they were named, and stays at the last, what it touched before still up; the next one waits until it has been seen there") {
        let (h, ids) = try rosters([CGPoint(x: 100, y: 100), CGPoint(x: 400, y: 100), CGPoint(x: 700, y: 100)]), before = picture(h)
        h.point(at: ids[2], ids[0], ids[1], say: "In this order")
        var rose: [Int?] = [nil, nil, nil]
        for at in stride(from: 16, through: 1600, by: 16) {
            h.play(16)
            for (index, up) in try h.up(ids, from: before).enumerated() where up && rose[index] == nil { rose[index] = at }
        }
        let times = rose.compactMap { $0 }
        expectEqual(times.count, 3)
        expect(times[2] < times[0] && times[0] < times[1], "\(times)")
        expect(times[0] - times[2] >= 200 && times[1] - times[0] <= 350, "\(times)")
        let card = try h.inView(ids[1]), dart = try require(darts(h).first)
        expect(isNear(dart.origin, CGPoint(x: card.maxX + 13, y: card.maxY + 8), 8), "\(dart) by \(card)")
        // It has been at the last for less than a second and a half.
        expectEqual(h.point(at: ids[0]), .inTurn(1))
        h.play(300)
        expectEqual(h.shown, [ids[2], ids[0], ids[1]])
        h.play(1500)
        expectEqual(h.shown, [ids[0]])
    },
    test("of more than it can go to it touches the last, and the rest come up after that") {
        let places = (0..<10).map { CGPoint(x: 90 + CGFloat($0 % 5) * 165, y: 150 + CGFloat($0 / 5) * 280) }
        let cards = places.enumerated().map { roster("r\($0)", at: $1, rows: ["one", "two"]) }.map { record in
            var record = record
            record.box?.size.width = 150
            return record
        }
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: cards))), ids = cards.map(\.id), before = picture(h)
        expectEqual(h.point(at: ids.map { HighlightTarget($0) }), .stays)
        var first: [Bool]?
        for _ in 0..<80 {
            h.play(16)
            let up = try h.up(ids, from: before)
            if first == nil, up.contains(true) { first = up }
        }
        expectEqual(first?.firstIndex(of: true), 9)
        expectEqual(first?.filter { $0 }.count, 1)
        expect(try h.up(ids, from: before).allSatisfy { $0 })
        expectEqual(darts(h).count, 1)
    },
    test("a row is pointed at from the card's side, level with it; two rows of a card, one after the other") {
        let (h, ids) = try rosters([CGPoint(x: 400, y: 300)]), card = try h.inView(ids[0])
        let row = try h.row("two", of: ids[0])
        h.point(at: [row], say: "This one")
        h.play(1500)
        let dart = try require(darts(h).first), two = card.minY + Roster.head + Roster.rowHeight * 1.5
        expect(abs(dart.minX - (card.maxX + 8 + 7)) <= 2, "\(dart) by \(card)")
        expect(abs(dart.minY - two) <= 7, "\(dart.minY) for a row at \(two)")
        h.highlights.dismiss()
        h.play(400)
        h.point(at: [try h.row("one", of: ids[0]), row])
        var tips: [CGFloat] = []
        for _ in 0..<75 {
            h.play(16)
            if let box = darts(h).first { tips.append(box.minY) }
        }
        expect(abs(try require(tips.last) - two) <= 7, "\(tips.suffix(3))")
        expect(tips.contains { abs($0 - (two - Roster.rowHeight)) <= 4 }, "the first before it: \(tips)")
    },
    test("it keeps clear of what stands by the card, and so do its words, on two lines where one has no room") {
        // A card in a corner of others: free on its left alone, and not far.
        let by = [CGRect(x: 420, y: 100, width: 200, height: 160), CGRect(x: 640, y: 100, width: 100, height: 270), CGRect(x: 420, y: 374, width: 320, height: 200),
                  CGRect(x: 60, y: 240, width: 190, height: 320)]
        let others = by.map { leaf("by", at: $0.origin, size: $0.size) }
        let (h, ids) = try rosters([CGPoint(x: 425, y: 280)], more: others)
        h.point(at: ids[0], say: "Every order there has ever been")
        h.play(1500)
        let dart = try require(darts(h).first), said = try require(words(h).first)
        for rect in by { expect(!rect.intersects(dart) && !rect.intersects(said), "\(dart), \(said) over \(rect)") }
        expect(dart.maxX < 425, "on its left: \(dart)")
        expect(said.height > 36, "two lines: \(said)")
    },
    test("with no room for them beside it, its words stand by the card, and it points all the same") {
        let by = [CGRect(x: 200, y: 60, width: 640, height: 208), CGRect(x: 640, y: 272, width: 200, height: 126), CGRect(x: 200, y: 272, width: 205, height: 126),
                  CGRect(x: 200, y: 440, width: 640, height: 200)]
        let (h, ids) = try rosters([CGPoint(x: 420, y: 290)], more: by.map { leaf("by", at: $0.origin, size: $0.size) })
        h.point(at: ids[0], say: "All of these words are always said, whatever is in the way of them")
        h.play(1500)
        expectEqual(darts(h).count, 1)
        // Its own pill's gray, or that of the words that stand on their own.
        let said = words(h) + boxes(of: [72, 72, 75], in: picture(h), near: 2)
        expect(said.contains { $0.width > 100 }, "\(said)")
    },
    test("a card with an outline of its own is pointed at from a little further off") {
        let (h, ids) = try rosters([CGPoint(x: 400, y: 300)])
        h.point(at: ids[0])
        h.play(1500)
        let plain = try require(darts(h).first)
        h.highlights.dismiss()
        h.play(400)
        h.editor.selection = ids[0]
        h.point(at: ids[0])
        h.play(1500)
        let outlined = try require(darts(h).first)
        expect(abs(outlined.minX - plain.minX - 2.8) <= 1 && abs(outlined.minY - plain.minY - 2.8) <= 1, "\(plain.origin) \(outlined.origin)")
        expectEqual(h.editor.selection, ids[0])
    },
    test("an arrow is pointed at by its line, away from both its ends, and its words stay off that") {
        let a = ShapeID(), z = ShapeID(), line = ShapeID()
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [leaf("a", at: CGPoint(x: 100, y: 300), id: a), leaf("z", at: CGPoint(x: 700, y: 300), id: z),
                                                                              wire(a, z, id: line)])))
        h.point(at: line, say: "Paid here")
        h.play(1500)
        let dart = try require(darts(h).first), said = try require(words(h).first)
        expect(dart.minX > 340 && dart.minX < 660, "\(dart)")
        expect(dart.minY > 350 && dart.minY < 366, "under the line at 350: \(dart)")
        expect(said.minY > 354, "\(said)")
    },
    test("the view goes to what is out of it, and the pointer is there first: over the thing as the view comes to rest") {
        let b = Apart(), h = try highlightHarness(b.file)
        expectEqual(h.point(at: b.far, say: "Over here"), .moves)
        var inView = 0
        while h.editor.camera != h.editor.cameraTarget {
            h.play(16)
            inView += darts(h).isEmpty ? 0 : 1
        }
        expect(inView > 8, "it is seen on the way: \(inView) frames")
        let card = try h.inView(b.far), dart = try require(darts(h).first)
        expect(isNear(dart.origin, CGPoint(x: card.maxX, y: card.maxY), 24), "\(dart) at \(card)")
    },
    test("they are busy: it stands at the view's edge, turned to the thing, the name behind it; a click there goes, and it is at the thing then") {
        let b = Apart(), h = try highlightHarness(b.file)
        h.press(at: CGPoint(x: 500, y: 350))
        h.drag(to: CGPoint(x: 540, y: 380))
        h.point(at: b.far)
        h.release()
        h.play(400)
        let label = try require(h.highlights.labels.first)
        expectEqual(label.name, "far")
        expect(CGRect(origin: .zero, size: view).insetBy(dx: 8, dy: 8).contains(label.rect), "\(label.rect)")
        expect(label.rect.maxX > view.width - 12, "at the right: \(label.rect)")
        expect(abs(try require(label.angle)) < 0.2)
        let yellow = darts(h)
        expect(!yellow.isEmpty && yellow.allSatisfy { label.rect.insetBy(dx: -2, dy: -2).contains($0) }, "\(yellow) in \(label.rect)")
        h.click(at: CGPoint(x: label.rect.midX, y: label.rect.midY))
        h.play(1500)
        expect(h.highlights.labels.isEmpty)
        let card = try h.inView(b.far), dart = try require(darts(h).first)
        expect(isNear(dart.origin, CGPoint(x: card.maxX + 13, y: card.maxY + 8), 8), "\(dart) by \(card)")
    },
    test("at the view's edge it takes a free place as it comes, then goes along evenly as the view pans and zooms, round a corner too, whatever passes under it") {
        let near = ShapeID(), far = ShapeID()
        // Cards all along that edge, with room for it between some of them.
        let others: [AnyShapeRecord] = (0..<60).map { index in
            let column = CGFloat(index % 4), row = CGFloat(index / 4)
            return leaf("c\(index)", at: CGPoint(x: 700 + column * 170, y: row * 130 - 900), size: CGSize(width: 140, height: 90))
        }
        let shapes = [leaf("near", at: CGPoint(x: 300, y: 300), id: near), leaf("far", at: CGPoint(x: 2600, y: 330), id: far)] + others
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: shapes)))
        h.press(at: CGPoint(x: 100, y: 600))
        h.drag(to: CGPoint(x: 140, y: 640))
        h.point(at: far)
        h.release()
        h.play(500)
        let first = try h.label("far")
        let cards = try others.map { try h.inView($0.id) }
        expect(cards.allSatisfy { !$0.intersects(first.insetBy(dx: 2, dy: 2)) }, "\(first) is over a card")
        let panned = try h.furthest("far", 200) { h.editor.camera.pan(by: CGSize(width: 0.4, height: $0 % 100 < 50 ? 2 : -2)) }
        let zoomed = try h.furthest("far", 60) { h.editor.camera.zoom(by: $0 < 30 ? 1.01 : 1 / 1.01, around: CGPoint(x: 500, y: 350)) }
        let turned = try h.furthest("far", 400) { _ in h.editor.camera.pan(by: CGSize(width: 0, height: -4)) }
        expect(panned < 6 && zoomed < 6 && turned < 20, "\(panned) as it pans, \(zoomed) as it zooms, \(turned) as it goes past the corner")
    },
    test("they scroll away from the one it is at: it is at another that can be seen, with its words, and at the edge for the first") {
        let (h, ids) = try rosters([CGPoint(x: 80, y: 300), CGPoint(x: 600, y: 300)])
        h.point(at: ids[0], ids[1], say: "Both of these")
        h.play(2000)
        let there = try h.inView(ids[1])
        expect(isNear(try require(darts(h).first).origin, CGPoint(x: there.maxX + 13, y: there.maxY + 5), 8))
        h.editor.camera.pan(by: CGSize(width: -40, height: 640))
        h.play(100)
        expectEqual(h.highlights.labels.count, 2, "both are out of it")
        h.editor.camera.pan(by: CGSize(width: 40, height: -640))
        h.editor.camera.pan(by: CGSize(width: 420, height: 0))
        h.play(400)
        expectEqual(h.highlights.labels.map(\.name), ["r1"])
        let card = try h.inView(ids[0])
        expect(darts(h).contains { isNear($0.origin, CGPoint(x: card.maxX + 13, y: card.maxY + 5), 8) }, "\(darts(h)) by \(card)")
        expect(words(h).contains { $0.minX > card.maxX && $0.minX < card.maxX + 60 }, "\(words(h)) by \(card)")
    },
    test("zoomed out with it there, it stays by the card's edge, as large as it was") {
        let (h, ids) = try rosters([CGPoint(x: 400, y: 300)])
        h.point(at: ids[0])
        h.play(1500)
        let was = try require(darts(h).first)
        for zoom in [0.9, 0.7, 0.45, 0.2] as [CGFloat] {
            h.editor.camera = Camera(origin: .zero, zoom: zoom)
            h.play(32)
            let card = try h.inView(ids[0]), dart = try require(darts(h).first)
            expect(abs(dart.width - was.width) <= 2, "\(dart) at \(zoom)")
            expect(dart.minX > card.midX && dart.minX < card.maxX + 24 && dart.minY > card.minY && dart.minY < card.maxY + 24, "\(dart) by \(card) at \(zoom)")
        }
    },
    test("with less motion it fades in where it rests, its words out") {
        let (h, ids) = try rosters([CGPoint(x: 400, y: 300)])
        let still = try highlightHarness(h.editor.file, reducesMotion: true)
        h.point(at: ids[0], say: "Every order")
        h.play(1500)
        still.point(at: ids[0], say: "Every order")
        still.play(100)
        expect(darts(still).isEmpty, "half there it is another color")
        still.play(200)
        expectEqual(darts(still), darts(h))
        expectEqual(words(still), words(h))
    },
])
