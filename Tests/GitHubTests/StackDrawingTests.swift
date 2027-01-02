import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import GitHub
import Selection
import TestKit
import Titles

// How a stack's card is drawn, by its pixels, and which pull requests it has room for, by its items, which are where they're drawn. A card at
// (100, 100) has its title's row from 108 to 130, its turn from 139, its first pull request from 169, each 46 tall, and its foot its last 36.

private let size = CGSize(width: 600, height: 520)

@MainActor private func drawn(_ face: CardFace?, height: CGFloat = 289, zoom: CGFloat = 1, dark: Bool = false) throws -> NSBitmapImageRep {
    let desk = CardDesk(), h = try desk.harness()
    desk.stacks[name("acme/shop#447")] = face ?? CardFace(isWaiting: true)
    h.stack("acme/shop#447", height: height)
    h.editor.camera = Camera(origin: .zero, zoom: zoom)
    return renderBitmap(h.editor, size: size, dark: dark)
}

/// Pull request `index` from the top, its node, and what's at its right end, on its second line.
private func row(_ index: Int) -> CGRect { CGRect(x: 100, y: 169 + CGFloat(index) * 46, width: 360, height: 46) }
private func node(_ index: Int) -> CGRect { CGRect(x: 113, y: row(index).minY + 6, width: 11, height: 11) }
private func checks(_ index: Int) -> CGRect { CGRect(x: 330, y: row(index).minY + 23, width: 116, height: 16) }

/// `count` pull requests, #461 up, `merged` of them in: the last to merge first, as a face lists them.
private func many(_ count: Int, merged: Int, says: String? = nil) -> CardFace {
    CardFace(isYours: true, title: "Search rewrite", note: "\(merged) of \(count) merged", lines: [.init(nil, "#\(461 + merged) Draft")],
             rows: (0..<count).reversed().map { index in
                 .init(name: name("acme/shop#\(461 + index)"), title: "Part \(index + 1)", words: index < merged ? "Merged Sunday" : "Draft",
                       place: index < merged ? .merged : index == merged ? .next : .open)
             }, base: "main", says: says)
}

/// The numbers of the pull requests a card of that height shows, and what it says of the rest.
@MainActor private func shown(_ face: CardFace, height: CGFloat) throws -> (numbers: [Int], more: String?, items: [ShapeItem]) {
    let desk = CardDesk(), h = try desk.harness()
    desk.stacks[name("acme/shop#447")] = face
    let items = h.editor.shapeItems(of: h.stack("acme/shop#447", height: height))
    return (items.compactMap { ($0.id.base as? PullName)?.number }, items.first { !($0.id.base is PullName) }?.title, items)
}

@MainActor let stackDrawingTests = Suite("A stack's card", [
    test("it is a pull request's paper, with its dot before the heading while one is the person's turn, and before what's merged with no heading") {
        let dot = CGRect(x: 118, y: 119, width: 2, height: 2)
        var untitled = HandFaces.stack
        untitled.title = nil
        for dark in [false, true] {
            for (face, isYours) in [(HandFaces.stack, true), (untitled, true), (HandFaces.waitingStack, false)] {
                let rep = try drawn(face, dark: dark)
                expectEqual(pixel(rep, at: CGPoint(x: 300, y: 104))[0], 235)
                expectEqual(has(turnBlue, rep, in: dot, within: 3), isYours)
                if isYours { expectEqual(ink(rep, in: CGRect(x: 126, y: 110, width: 8, height: 20)), 0, "what's after it is clear of it") }
            }
        }
    },
    test("each pull request has a node on the rail: hollow, ringed in blue for the next to merge, and full of purple once merged") {
        for dark in [false, true] {
            let rep = try drawn(HandFaces.stack, dark: dark), blue = [10, 132, 255], purple = [146, 41, 178]
            func middle(_ index: Int) -> CGRect { CGRect(x: 118, y: node(index).midY - 0.5, width: 1, height: 1) }
            expect(!has(blue, rep, in: node(0)) && !has(purple, rep, in: node(0)), "open")
            expect(has(blue, rep, in: node(1), within: 60), "the next")
            for index in [0, 1] { expect(has([235, 235, 235], rep, in: middle(index), within: 12), "hollow") }
            for index in [2, 3] { expect(has(purple, rep, in: middle(index), within: 12), "merged") }
            for index in 0..<4 { expect(ink(rep, in: CGRect(x: 117, y: node(index).maxY + 8, width: 3, height: 10)) > 5, "the rail under \(index)") }
        }
    },
    test("a pull request's checks are at its right, red where one failed and nothing where it's merged, and the branch they go into is at the foot") {
        let rep = try drawn(HandFaces.stack), red = [188, 0, 20]
        expect(has(red, rep, in: checks(1)), "failed")
        expect(!has(red, rep, in: checks(0)) && ink(rep, in: checks(0)) > 60, "passed")
        for index in [2, 3] { expectEqual(ink(rep, in: checks(index)), 0, "merged") }
        expect(ink(rep, in: CGRect(x: 135, y: 353, width: 40, height: 24)) > 30, "main")
    },
    test("an agent's line is on yellow in the foot's place, and every pull request stays") {
        var said = HandFaces.stack
        said.says = "#440 already used migration 0142."
        let rep = try drawn(said), band = CGRect(x: 440, y: 370, width: 2, height: 2)
        expect(has([255, 228, 138], rep, in: band, within: 3))
        expect(!has([255, 228, 138], try drawn(HandFaces.stack), in: band, within: 3))
        expectEqual(try shown(said, height: 289).numbers, [452, 451, 450, 447])
        expect(has([146, 41, 178], rep, in: node(3)), "the lowest")
    },
    test("one shorter than its rows shows those it has room for, the next to merge always among them, and says how many more there are") {
        // 9, 4 of them in: #465 is next.
        for (height, numbers, more) in [(519, Array((461...469).reversed()), nil), (381, [469, 468, 467, 466, 465, 464], "3 more"),
                                        (335, [469, 468, 467, 466, 465], "4 more"), (289, [468, 467, 466, 465], "5 more"),
                                        (173, [465], "8 more")] as [(CGFloat, [Int], String?)] {
            let got = try shown(many(9, merged: 4), height: height)
            expectEqual(got.numbers, numbers, "\(height)")
            expectEqual(got.more, more, "\(height)")
        }
        expectEqual(try shown(many(9, merged: 9), height: 289).numbers, [469, 468, 467, 466], "none is next once all are in")
        let said = try shown(many(9, merged: 4, says: "#465 waits on the new ranking."), height: 173)
        expectEqual(said.numbers, [465], "an agent's line, at the least height")
        expectEqual(said.more, "8 more")
        let rep = try drawn(many(9, merged: 4), height: 173)
        expect(ink(rep, in: CGRect(x: 420, y: 237, width: 28, height: 24)) > 20, "drawn at the foot's right")
    },
    test("its rows stay inside it, one under another, at any size it can be resized to") {
        for height in stride(from: CGFloat(173), through: 560, by: 9) {
            for says in [nil, "Waits on the ranking."] {
                let items = try shown(many(9, merged: 4, says: says), height: height).items
                expect(items.contains { ($0.id.base as? PullName)?.number == 465 }, "\(height)")
                for (above, below) in zip(items, items.dropFirst()) { expect(above.rect.maxY <= below.rect.minY + 0.01, "\(height): \(above.rect) \(below.rect)") }
                expect(items.last!.rect.maxY <= 100 + height - (says == nil ? 0 : 34) + 0.01, "\(height), \(says ?? "no line"): \(items.last!.rect)")
            }
        }
    },
    test("before its pull requests are known it's hollow nodes and bars, as many as it has room for, and none can be selected") {
        let rep = try drawn(nil, height: 243)
        for index in 0..<3 {
            expect(ink(rep, in: node(index)) > 10, "a node")
            let bar = pixel(rep, at: CGPoint(x: 150, y: row(index).minY + 11))
            expect(bar[0] < 230 && bar[0] > 190, "a grey bar: \(bar)")
        }
        expectEqual(ink(rep, in: CGRect(x: 110, y: 309, width: 340, height: 30)), 0, "no foot")
        expectEqual(try shown(CardFace(isWaiting: true), height: 243).items.count, 0)
    },
    test("text too long is cut and never runs into what's at the right, or out of the card") {
        let long = String(repeating: "delete the old sessions ", count: 6)
        var face = HandFaces.stack
        face.title = long
        face.rows[0].title = long
        face.rows[0].words = long
        face.rows[1].checks = .init(.failed, long)
        let rep = try drawn(face)
        expectEqual(ink(rep, in: CGRect(x: 448, y: 108, width: 10, height: 22)), 0)
        expectEqual(ink(rep, in: CGRect(x: 448, y: 141, width: 10, height: 210)), 0)
        for y in [row(0).minY + 2, row(0).minY + 23, 110] {
            expect((300..<420).contains { x in ink(rep, in: CGRect(x: CGFloat(x), y: y, width: 7, height: 16)) == 0 }, "room at \(y)")
        }
        expect(ink(rep, in: CGRect(x: 135, y: row(1).minY + 23, width: 50, height: 16)) > 40, "its words keep some room")
    },
    test("with no heading, how much of it is merged stands in the heading's place, and at the row's end once there's one") {
        let place = CGRect(x: 113, y: 108, width: 90, height: 22), end = CGRect(x: 356, y: 108, width: 92, height: 22)
        var face = HandFaces.stack
        let headed = try drawn(face)
        expect(ink(headed, in: place) > 40 && ink(headed, in: end) > 40, "the heading, and the count at the end")
        face.title = nil
        let bare = try drawn(face)
        expect(ink(bare, in: place) > 40, "the count in the heading's place")
        expectEqual(ink(bare, in: end), 0)
    },
    test("nothing changes size as facts arrive, change and go") {
        let desk = CardDesk(), h = try desk.harness(), id = h.stack("acme/shop#447", height: 243)
        for face in [HandFaces.stack, many(9, merged: 2), CardFace(lines: [.init(.noAccess, "Not found, or no access")]), CardFace(isWaiting: true)] {
            desk.stacks[name("acme/shop#447")] = face
            _ = renderBitmap(h.editor, size: size)
            expectEqual(h.editor.shapeContext.frame(of: try require(h.editor.document[id])), CGRect(x: 100, y: 100, width: 360, height: 243))
        }
    },
    test("it's laid out once for what it says and its size, and never again as the board moves") {
        let desk = CardDesk(), h = try desk.harness(), id = h.stack("acme/shop#447")
        desk.stacks[name("acme/shop#447")] = many(7, merged: 1)
        _ = renderBitmap(h.editor, size: size)
        let before = CardLayouts.laidOut
        h.editor.camera = Camera(origin: CGPoint(x: 10, y: 10), zoom: 1.2)
        h.editor.transact { $0.moveBox(id, to: CGPoint(x: 120, y: 105)) }
        _ = renderBitmap(h.editor, size: size)
        expectEqual(CardLayouts.laidOut, before)
        h.editor.transact { $0.update(id, as: StackCard.self) { $0.frame.size.height = 243 } }
        _ = renderBitmap(h.editor, size: size)
        expectEqual(CardLayouts.laidOut, before + 1, "shorter, it shows others")
    },
    test("zoomed out at 20% it's paper, a bar and a node for each pull request and no text: what failed in red, the next in blue, merged in purple, and the dot clear of them") {
        for dark in [false, true] {
            let layouts = CardLayouts.laidOut
            let yours = try drawn(HandFaces.stack, zoom: 0.2, dark: dark), theirs = try drawn(HandFaces.waitingStack, height: 197, zoom: 0.2, dark: dark)
            expectEqual(CardLayouts.laidOut, layouts, "no text is set")
            expectEqual(pixel(yours, at: CGPoint(x: 88, y: 70))[0], 235)
            expectEqual(pixel(theirs, at: CGPoint(x: 88, y: 55))[0], 235)
            expect(has(turnBlue, yours, in: CGRect(x: 23, y: 23, width: 2, height: 2), within: 3), "the dot")
            expect(has([217, 45, 45], yours, in: CGRect(x: 24, y: 29, width: 20, height: 3)), "what failed")
            // The nodes are at x 23.65, y 36, 45.2, 54.4 and 63.6.
            func dot(_ index: Int) -> CGRect { CGRect(x: 23, y: 35.5 + CGFloat(index) * 9.2, width: 1, height: 1) }
            expect(has([10, 132, 255], yours, in: dot(1)), "the next")
            for index in [2, 3] { expect(has([146, 41, 178], yours, in: dot(index)), "merged") }
            expect(!has([10, 132, 255], yours, in: dot(0)), "open")
            expect(has([10, 132, 255], theirs, in: dot(1)), "the next of one that waits on somebody")
        }
    },
    test("its name is in the pill over it, as anyone would say it, with a stack's symbol, the same whoever's turn it is") {
        let desk = CardDesk(), h = try desk.harness(), id = h.stack("acme/shop#447")
        for face in [HandFaces.stack, HandFaces.waitingStack] {
            desk.stacks[name("acme/shop#447")] = face
            h.editor.adornmentsDidChange(for: [id])
            let pill = try require(h.editor.adornmentFrames(of: id).first?.label)
            expectEqual(pill.text, "acme/shop#447 stack")
            expectEqual(pill.systemImage, "square.stack.3d.up")
            expect(pill.tint == nil)
        }
    },
])
