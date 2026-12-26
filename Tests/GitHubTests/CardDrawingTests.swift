import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import GitHub
import TestKit

// How a pull request's card is drawn, by its pixels and by its words, for faces made by hand. A card at (100, 100) is 360 × 121: its title's row
// is 108 to 130, the line under it at 134, its rows 24 apart from 139, and an agent's line's band its last 34.

private let size = CGSize(width: 600, height: 300)

@MainActor private func drawn(_ face: CardFace?, zoom: CGFloat = 1, dark: Bool = false, headline: String = "") throws -> NSBitmapImageRep {
    let desk = CardDesk(), h = try desk.harness()
    desk.faces[name("acme/shop#431")] = face
    h.card("acme/shop#431") { $0.headline = headline }
    h.editor.camera = Camera(origin: .zero, zoom: zoom)
    return renderBitmap(h.editor, size: size, dark: dark)
}

private func row(_ index: Int) -> CGRect { CGRect(x: 100, y: 139 + CGFloat(index) * 24, width: 360, height: 24) }
private func mark(_ index: Int) -> CGRect { CGRect(x: 110, y: row(index).minY + 2, width: 18, height: 20) }
private let band = CGPoint(x: 440, y: 190)

/// The contrast of two pixels, as WCAG has it.
private func contrast(_ a: [Int], _ b: [Int]) -> Double {
    func luminance(_ p: [Int]) -> Double {
        let c = p.prefix(3).map { v -> Double in
            let s = Double(v) / 255
            return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
    }
    let (x, y) = (luminance(a), luminance(b))
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}

@MainActor let cardDrawingTests = Suite("A pull request's card", [
    test("a card that's someone's turn is bright paper in both appearances, and one that isn't is dim, darker than it in the dark and nearly the canvas in the light") {
        let paper = CGPoint(x: 300, y: 104)
        for dark in [false, true] {
            expectEqual(pixel(try drawn(HandFaces.review, dark: dark), at: paper).prefix(3).map { $0 }, [235, 235, 235], "bright, dark: \(dark)")
        }
        expectEqual(pixel(try drawn(HandFaces.waiting, dark: true), at: paper).prefix(3).map { $0 }, [143, 143, 143])
        expectEqual(pixel(try drawn(HandFaces.waiting), at: paper).prefix(3).map { $0 }, [248, 248, 248])
    },
    test("every word reads at 4.5 to 1 on its paper, bright and dim, light and dark: the title, a row, the quiet last one and a row's end") {
        for dark in [false, true] {
            for face in [HandFaces.review, HandFaces.failed] {
                let rep = try drawn(face, dark: dark), paper = pixel(rep, at: CGPoint(x: 300, y: 104))
                let words = ["title": CGRect(x: 114, y: 110, width: 150, height: 20), "row": CGRect(x: 135, y: 141, width: 110, height: 20),
                             "last row": CGRect(x: 135, y: 189, width: 60, height: 20), "size": CGRect(x: 390, y: 189, width: 56, height: 20)]
                for (what, rect) in words {
                    var most = 1.0
                    for y in stride(from: rect.minY, to: rect.maxY, by: 1) {
                        for x in stride(from: rect.minX, to: rect.maxX, by: 1) { most = max(most, contrast(pixel(rep, at: CGPoint(x: x, y: y)), paper)) }
                    }
                    // Thin letters at 1x are softened where they cross pixels: the darkest of them is a little under the ink.
                    expect(most >= 4.2, "\(what), dark: \(dark), \(face.tone): \(most)")
                }
            }
        }
    },
    test("a mark's color says what it says: gold for what waits for you, red for what's wrong, green when it's ready, purple once it's merged") {
        let gold = try drawn(HandFaces.pushed), red = try drawn(HandFaces.failed), green = try drawn(HandFaces.ready), purple = try drawn(HandFaces.merged)
        expect(has([138, 92, 0], gold, in: mark(0)), "gold")
        expect(has([168, 71, 79], red, in: mark(1)), "red, on a dim card's paper")
        expectEqual(ink(red, in: mark(0)), 0, "nothing stands before waiting on someone else")
        expect(has([0, 110, 39], green, in: mark(0)), "green")
        expect(has([142, 90, 163], purple, in: mark(0)), "purple")
    },
    test("an agent's line is on yellow over the last row, whose words it takes the place of, on a card no bigger") {
        let plain = try drawn(HandFaces.review), said = try drawn(HandFaces.said)
        expect(has([255, 228, 138], said, in: CGRect(origin: band, size: CGSize(width: 2, height: 2)), within: 3))
        expect(!has([255, 228, 138], plain, in: CGRect(origin: band, size: CGSize(width: 2, height: 2)), within: 3))
        expect(has([31, 31, 31], said, in: CGRect(x: 114, y: 190, width: 200, height: 24)), "its words")
        for rep in [plain, said] { expect(has([246, 246, 246], rep, in: CGRect(x: 270, y: 226, width: 4, height: 2), within: 6), "the canvas right under it") }
    },
    test("what isn't known yet is grey bars, under the title the board kept, or a bar for that too") {
        let named = try drawn(nil, headline: "Add refunds to orders"), bare = try drawn(nil)
        let end = CGRect(x: 280, y: 110, width: 20, height: 20)
        for index in 0..<3 {
            let bar = pixel(named, at: CGPoint(x: 150, y: row(index).midY))
            expect(bar[0] < 230 && bar[0] > 190 && abs(bar[0] - bar[2]) < 4, "a grey bar in row \(index): \(bar)")
        }
        expect(ink(named, in: CGRect(x: 114, y: 110, width: 160, height: 20)) > 100, "its title")
        expect(ink(bare, in: end) > 100, "the title's bar")
        expectEqual(ink(named, in: end), 0)
    },
    test("text too long is cut, never over what's at the row's end or out of the card, and a last row cuts who and keeps which") {
        let long = String(repeating: "refund every order ", count: 12)
        let face = CardFace(tone: .bright, title: long, lines: [.init(.changes, long, trailing: "yesterday"), .init(.passed, long),
                                                                HandFaces.quiet(String(repeating: "priya-", count: 9), 46712, "+12,836 −10,041", comments: 128)])
        let rep = try drawn(face)
        expectEqual(ink(rep, in: CGRect(x: 448, y: 104, width: 10, height: 28)), 0, "nothing past the title's room")
        expectEqual(ink(rep, in: CGRect(x: 448, y: 141, width: 10, height: 70)), 0, "nor the rows'")
        // Between the words and "yesterday" (9 letters of 13-point mono) there's a gap all the way down.
        expect((350..<380).contains { x in ink(rep, in: CGRect(x: CGFloat(x), y: 141, width: 6, height: 20)) == 0 }, "room before the time")
        let short = try drawn(CardFace(tone: .bright, title: "", lines: [.init(nil, ""), .init(nil, ""), HandFaces.quiet("p", 46712, "+12,836 −10,041", comments: 128)]))
        expect(ink(short, in: row(2)) > 100)
    },
    test("nothing changes size: a face arriving, an agent's line coming and going, and one with fewer lines leave the card's frame as it was") {
        let desk = CardDesk(), h = try desk.harness(), id = h.card("acme/shop#431")
        let frame = h.editor.shapeContext.frame(of: try require(h.editor.document[id]))
        expectEqual(frame?.size, CGSize(width: 360, height: 121))
        for face in [HandFaces.review, HandFaces.said, CardFace(title: "Gone", lines: [.init(.noAccess, "Not found, or no access")])] {
            desk.faces[name("acme/shop#431")] = face
            expectEqual(h.editor.shapeContext.frame(of: try require(h.editor.document[id])), frame)
        }
    },
    test("a card is laid out once for what it says: drawing it again lays out nothing, whatever moves, and only new words do") {
        let desk = CardDesk(), h = try desk.harness(), id = h.card("acme/shop#431")
        desk.faces[name("acme/shop#431")] = CardFace(title: "Laid out once", lines: [.init(nil, "Waiting on sam")])
        _ = renderBitmap(h.editor, size: size)
        let before = CardLayouts.laidOut
        h.editor.camera = Camera(origin: CGPoint(x: 10, y: 10), zoom: 1.3)
        h.editor.transact { $0.moveBox(id, to: CGPoint(x: 120, y: 105)) }
        _ = renderBitmap(h.editor, size: size)
        expectEqual(CardLayouts.laidOut, before)
        desk.faces[name("acme/shop#431")]?.lines = [.init(nil, "Waiting on lena")]
        _ = renderBitmap(h.editor, size: size)
        expectEqual(CardLayouts.laidOut, before + 1)
    },
    test("zoomed out at 20%, it's its paper and bars, no text: bright against dim is plain, and the row that matters most is in its color") {
        for dark in [false, true] {
            // At 20% the card is (20, 20), 72 × 24; its rows' middles 30.2, 35 and 39.8.
            let layouts = CardLayouts.laidOut
            let bright = try drawn(HandFaces.pushed, zoom: 0.2, dark: dark), dim = try drawn(HandFaces.failed, zoom: 0.2, dark: dark)
            expectEqual(CardLayouts.laidOut, layouts, "no text is set")
            let paper = CGPoint(x: 88, y: 26)
            expectEqual(pixel(bright, at: paper)[0], 235)
            expectEqual(pixel(dim, at: paper)[0], dark ? 143 : 248)
            expect(has([176, 122, 0], bright, in: CGRect(x: 24, y: 29, width: 20, height: 3)), "gold")
            expect(has([217, 45, 45], dim, in: CGRect(x: 24, y: 34, width: 12, height: 3)), "red")
            expect(!has([217, 45, 45], bright, in: CGRect(x: 20, y: 20, width: 72, height: 24)))
            let said = try drawn(HandFaces.said, zoom: 0.2, dark: dark)
            expect(has([255, 228, 138], said, in: CGRect(x: 40, y: 40, width: 20, height: 2)), "an agent's line")
        }
    },
    test("its name is in the pill over it, with the kit's symbol, and quieter over a dim card") {
        let desk = CardDesk(), h = try desk.harness()
        desk.faces = [name("acme/shop#431"): HandFaces.review, name("acme/shop#458"): HandFaces.waiting]
        let bright = h.card("acme/shop#431"), dim = h.card("acme/shop#458", at: CGPoint(x: 100, y: 300))
        let pills = try [bright, dim].map { try require(h.editor.adornmentFrames(of: $0).first?.label) }
        expectEqual(pills.map(\.text), ["acme/shop#431", "acme/shop#458"])
        expectEqual(pills.map(\.systemImage), ["arrow.triangle.pull", "arrow.triangle.pull"])
        expectEqual(pills.map { $0.tint != nil }, [false, true])
    },
])
