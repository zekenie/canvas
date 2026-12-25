import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import Keyboard
import Selection
import TestKit
import Titles

// An arrow drawn for the distance it is seen from (`ArrowLevels`). Zoomed out, the arrows at rows too small to make out end at the
// border of what holds them, and those that then join the same two things are one line, which is one thing to hover, click, walk to
// and hear. Rosters stand in for tables and paddocks for frames: arrows know no kind.

/// Frames of tables with keys between their rows, seen in a view of 1000 by 800. Far to the right of all a test looks at are two frames
/// more with 101 keys between them, so that the board has a crowd of arrows, without which nothing is merged; `isCrowded` false for none.
@MainActor struct FarBoard {
    static let view = CGSize(width: 1000, height: 800)
    /// All a test looks at: the crowd is past it.
    static let near = CGRect(x: -20_000, y: -20_000, width: 60_000, height: 60_000)
    let h: EditorHarness
    var editor: CanvasEditor { h.editor }

    struct Table {
        let id: ShapeID
        let rows: [RosterRow]
        /// An end at a row, or at the table as a whole.
        func end(_ row: Int? = nil) -> ArrowTerminal {
            guard let row else { return id.whole }
            return .bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 1, y: 0.5), isPrecise: true, isExact: true, part: rows[row].id))
        }
    }

    init(zoom: CGFloat = 0.15, isCrowded: Bool = true, more: [any CanvasPlugin] = [], document: CanvasDocument = CanvasDocument()) throws {
        let fixtures = Contributor(id: "level-fixtures") { registrar in
            registrar.arrowPartRule { $0.shape.kind == Roster.kind }
            registrar.title(Paddock.self)
            registrar.title(Roster.self)
        }
        h = try EditorHarness(plugins: arrowsPlugins(before: [RostersPlugin(), PaddocksPlugin()], more: [fixtures] + more), document: document)
        h.editor.viewportDidResize(to: Self.view)
        h.zoom(to: zoom)
        guard isCrowded else { return }
        let tables = [100_000, 102_000].map { x in table(at: CGPoint(x: x + 400, y: 360), in: frame(CGRect(x: x, y: 0, width: 1000, height: 800))) }
        arrows(101, from: tables[0], to: tables[1])
    }

    func frame(_ rect: CGRect, _ title: String = "", in frame: ShapeID? = nil) -> ShapeID {
        var record = ShapeRecord(Paddock(rect))
        if !title.isEmpty { record[TitleProperty.self] = title }
        let made = record
        editor.transact { $0.insert(made) }
        if let frame { editor.put([record.id], in: frame) }
        return record.id
    }

    /// A table of three rows, 200 by 80, in a frame or on the board.
    func table(at origin: CGPoint, _ title: String = "", in frame: ShapeID? = nil) -> Table {
        let rows = ["one", "two", "three"].map { RosterRow(name: $0) }
        var record = ShapeRecord(Roster(CGRect(origin: origin, size: CGSize(width: 200, height: 80)), rows: rows))
        if !title.isEmpty { record[TitleProperty.self] = title }
        let made = record
        editor.transact { $0.insert(made) }
        if let frame { editor.put([record.id], in: frame) }
        return Table(id: record.id, rows: rows)
    }

    @discardableResult
    func arrow(_ start: ArrowTerminal, _ end: ArrowTerminal, startArrowhead: Bool = false, endArrowhead: Bool = true, behind: Bool = false) -> ShapeID {
        var arrow = Arrow(start: start, end: end)
        arrow.startArrowhead = startArrowhead
        arrow.endArrowhead = endArrowhead
        arrow.behind = behind
        return h.add(arrow)
    }

    /// Arrows between the rows of two tables, each pair of rows in turn, in one commit.
    @discardableResult
    func arrows(_ count: Int, from: Table, to: Table) -> [ShapeID] {
        let made = (0..<count).map { ShapeRecord(Arrow(start: from.end($0 % 3), end: to.end($0 / 3 % 3))) }
        editor.transact { transaction in for arrow in made { transaction.insert(arrow) } }
        return made.map(\.id)
    }

    /// The arrows drawn as themselves now, back to front.
    var drawn: [ShapeID] { editor.paintOrder(in: Self.near).filter { $0.kind == Arrow.kind }.map(\.id) }
    /// The lines drawn for several, each by its arrows.
    var lines: [MergedShapes] { editor.mergedShapes(in: Self.near) }
    var lined: [Set<ShapeID>] { lines.map { Set($0.shapes) } }

    /// The ends of a line, world units.
    func ends(_ line: MergedShapes) -> (CGPoint, CGPoint) {
        var points: [CGPoint] = []
        line.path.applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: points.append(element.pointee.points[0])
            case .addCurveToPoint: points.append(element.pointee.points[2])
            default: break
            }
        }
        return (points[0], points[points.count - 1])
    }
}

private extension ShapeID {
    /// An arrow's end at the shape as a whole.
    var whole: ArrowTerminal { .bound(ArrowBinding(shapeID: self, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false)) }
}

/// Two frames side by side, `Orders` and `Billing`, with a table in the middle of each and one arrow or more between the tables' rows.
@MainActor private struct TwoFrames {
    let b: FarBoard, left: ShapeID, right: ShapeID, orders: FarBoard.Table, invoices: FarBoard.Table
    static let leftBox = CGRect(x: 0, y: 0, width: 1000, height: 800), rightBox = CGRect(x: 2000, y: 0, width: 1000, height: 800)
    init(zoom: CGFloat = 0.15, isCrowded: Bool = true) throws {
        b = try FarBoard(zoom: zoom, isCrowded: isCrowded)
        left = b.frame(Self.leftBox, "Orders")
        right = b.frame(Self.rightBox, "Billing")
        orders = b.table(at: CGPoint(x: 400, y: 360), "orders", in: left)
        invoices = b.table(at: CGPoint(x: 2400, y: 360), "invoices", in: right)
    }

    /// `count` arrows from orders to invoices.
    func keys(_ count: Int) -> [ShapeID] { b.arrows(count, from: orders, to: invoices) }
}

private let canvas = CGSize(width: 1000, height: 800)
private func near(_ a: CGFloat, _ b: CGFloat, _ by: CGFloat = 0.5) -> Bool { abs(a - b) <= by }

@MainActor let arrowLevelTests = Suite("Arrows seen from afar", [
    test("nothing is merged or left out on a board with a hundred arrows bound at both ends or fewer, however far it is seen from; with one more the lines are there") {
        let two = try TwoFrames(zoom: 0.2, isCrowded: false), b = two.b, keys = two.keys(100)
        for zoom: CGFloat in [0.2, 0.15, 0.08] {
            b.h.zoom(to: zoom)
            expectEqual(b.drawn, keys, "at \(zoom)")
            expectEqual(b.lined, [], "at \(zoom)")
        }
        // One bound at one end joins nothing, and is no more of a crowd.
        let loose = b.arrow(two.orders.end(0), .free(CGPoint(x: 1500, y: 1500)))
        expectEqual(b.drawn, keys + [loose])
        let one = b.arrow(two.orders.end(0), two.invoices.end(0))
        expectEqual(b.lined, [Set(keys + [one])])
        expectEqual(b.drawn, [loose])
        b.editor.undo()
        expectEqual(b.lined, [])
        expectEqual(b.drawn, keys + [loose])
    },
    test("the arrows between two frames whose rows can't be made out are one line, from border to border; none is drawn or hit as itself") {
        let two = try TwoFrames(), b = two.b, keys = two.keys(4)
        expectEqual(b.drawn, [])
        expectEqual(b.lined, [Set(keys)])
        let line = try require(b.lines.first), (tail, tip) = b.ends(line)
        expectEqual(tail.x, 1000, "leaves the right side of the one")
        expectEqual(tip.x, 2000, "and arrives at the left side of the other")
        expect((80...720).contains(tail.y) && (80...720).contains(tip.y), "clear of the corners: \(tail), \(tip)")
        expect(near(line.width, 0.8 + 0.55 * 2, 0.001), "as wide as four are: \(line.width)")
        expectEqual(b.editor.shape(at: CGPoint(x: 1500, y: 400)), nil)
        expectEqual(b.editor.mergedShapes(at: CGPoint(x: 1500, y: (tail.y + tip.y) / 2))?.shapes, keys)
        expectEqual(b.editor.mergedShapes(for: keys[2])?.shapes, keys)
        b.h.zoom(to: 0.36)
        expectEqual(b.lined, [], "over 35% every arrow is itself")
        expectEqual(b.drawn, keys)
        b.h.zoom(to: 0.34)
        expectEqual(b.lined, [Set(keys)])
    },
    test("a line is as wide as its arrows are many: 0.8 view points for one and 0.55 more each time there are twice as many, 6 at most, at every zoom") {
        for (count, width) in [(1, 0.8), (2, 1.35), (8, 2.45), (64, 4.1), (1200, 6)] as [(Int, CGFloat)] {
            let two = try TwoFrames()
            _ = two.keys(count)
            expectEqual(two.b.lines.map(\.shapes.count), [count])
            expect(near(two.b.lines.first?.width ?? 0, width, 0.001), "\(count): \(two.b.lines.first?.width ?? 0)")
            two.b.h.zoom(to: 0.08)
            expect(near(two.b.lines.first?.width ?? 0, width, 0.001), "\(count) from further away")
        }
    },
    test("a line goes the way most of its arrows go, headed at each end some of them are, and says so") {
        let two = try TwoFrames(), b = two.b
        let back = b.arrow(two.invoices.end(0), two.orders.end(1))
        expectEqual(b.ends(b.lines[0]).0.x, 2000, "one from billing")
        expectEqual(b.lines[0].title.hasPrefix("Arrow"), true, "one alone is said as itself: \(b.lines[0].title)")
        let forth = two.keys(2)
        expectEqual(b.lined, [Set(forth + [back])])
        expectEqual(b.ends(b.lines[0]).0.x, 1000, "two of three from orders")
        expectEqual(b.lines[0].title, "3 arrows, between Orders and Billing")
        b.editor.transact { $0.delete([back]) }
        expectEqual(b.lines[0].title, "2 arrows, from Orders to Billing")
        // Bound the other way round, headed at its start: it goes from orders all the same.
        b.arrow(two.invoices.end(2), two.orders.end(2), startArrowhead: true, endArrowhead: false)
        expectEqual(b.lines[0].title, "3 arrows, from Orders to Billing")
        // Headed at both ends, the line's ink is at both boxes.
        b.arrow(two.orders.end(2), two.invoices.end(2), startArrowhead: true)
        expectEqual(b.lines[0].title, "4 arrows, between Orders and Billing")
    },
    test("a frame that is most of what is seen is never closed: one database's keys show at every zoom, in the view it fills and in one it is a stamp in") {
        let b = try FarBoard(zoom: 0.34, isCrowded: false), database = b.frame(CGRect(x: 0, y: 0, width: 2400, height: 1600), "shop")
        let tables = (0..<10).map { b.table(at: CGPoint(x: 100 + CGFloat($0 % 5) * 450, y: 200 + CGFloat($0 / 5) * 700), in: database) }
        // Eleven from each table, to others: more than a hundred.
        let keys = (0..<110).map { index -> ShapeID in
            let from = index / 11, to = (from + 1 + index % 9) % 10
            return b.arrow(tables[from].end(index % 3), tables[to].end(index % 2))
        }
        for zoom: CGFloat in [0.34, 0.2, 0.1, 0.05, 0.02] {
            b.h.zoom(to: zoom)
            expectEqual(Set(b.drawn), Set(keys), "at \(zoom)")
            expectEqual(b.lined, [], "at \(zoom)")
        }
        // With others beside it, small, its keys close with it.
        let others = (1..<4).map { b.frame(CGRect(x: CGFloat($0) * 3000, y: 0, width: 2400, height: 1600)) }
        b.h.zoom(to: 0.1)
        expectEqual(b.drawn, [])
        expectEqual(b.lined, [], "nothing goes from one to another")
        // Near enough to fill the view, it is open again: 0.34 of it is 816 by 544 of a view of 1000 by 800.
        b.h.zoom(to: 0.34)
        expectEqual(Set(b.drawn), Set(keys))
        _ = others
    },
    test("a board of notes and frames is as it was: arrows between whole shapes 16 view points or more across are themselves, wherever those are") {
        let b = try FarBoard(zoom: 0.3)
        let frames = (0..<2).map { b.frame(CGRect(x: CGFloat($0) * 2000, y: 0, width: 1400, height: 1000)) }
        let notes = (0..<8).map { index -> ShapeID in
            let column = CGFloat(index % 2), row = CGFloat(index / 2 % 2), frame = CGFloat(index / 4)
            return b.h.add(Box(CGRect(x: 100 + column * 600 + frame * 2000, y: 100 + row * 500, width: 200, height: 200)))
        }
        b.editor.put(Array(notes[..<4]), in: frames[0])
        b.editor.put(Array(notes[4...]), in: frames[1])
        let arrows = [(0, 1), (0, 2), (1, 3), (4, 5), (3, 4), (0, 7), (1, 0)].map { b.arrow(notes[$0].whole, notes[$1].whole) }
        for zoom: CGFloat in [0.3, 0.15, 0.081] {
            b.h.zoom(to: zoom)
            expectEqual(Set(b.drawn), Set(arrows), "at \(zoom)")
            expectEqual(b.lined, [], "at \(zoom)")
        }
        b.h.zoom(to: 0.079)
        expectEqual(b.drawn, [], "a note of 200 is 15.8 view points: it can't be made out")
        expectEqual(b.lined, [Set([arrows[4], arrows[5]])], "the two from frame to frame")
    },
    test("what goes on in a closed frame isn't drawn, but where the frame is 400 view points long: one line for each two of its cards") {
        let b = try FarBoard(zoom: 0.3)
        let frame = b.frame(CGRect(x: 0, y: 0, width: 1400, height: 1000)), other = b.frame(CGRect(x: 2000, y: 0, width: 1400, height: 1000))
        let tables = [CGPoint(x: 100, y: 100), CGPoint(x: 900, y: 100), CGPoint(x: 100, y: 700)].map { b.table(at: $0, in: frame) }
        let between = (0..<3).map { b.arrow(tables[0].end($0), tables[1].end($0)) }, single = b.arrow(tables[0].end(2), tables[2].end(0))
        let within = b.arrow(tables[1].end(0), tables[1].end(2)), whole = b.arrow(tables[1].end(), tables[2].end())
        expectEqual(Set(b.lined), [Set(between), Set([single])], "420 view points: a line for each two joined by rows")
        expectEqual(Set(b.drawn), [within, whole], "one between two whole shapes, and one within a card, as they are")
        b.h.zoom(to: 0.28)
        expectEqual(b.lined, [], "392: nothing")
        expectEqual(b.drawn, [])
        _ = other
    },
    test("an arrow whose end is a closed frame itself is one of the lines there, with the others between the same two or alone; at a card or an open frame it is itself") {
        let two = try TwoFrames(), b = two.b, keys = two.keys(2)
        let whole = b.arrow(two.left.whole, two.right.whole)
        expectEqual(b.lined, [Set(keys + [whole])], "from the one to the other as theirs are")
        expectEqual(b.drawn, [])
        // Closed for the arrow in it, which goes to a card; `bare` holds nothing an arrow points at, so there is nothing in it to close.
        let archive = b.frame(CGRect(x: 0, y: 1200, width: 1000, height: 800)), old = b.table(at: CGPoint(x: 400, y: 1500), in: archive)
        let note = b.h.add(Box(CGRect(x: 2000, y: 1200, width: 300, height: 300))), bare = b.frame(CGRect(x: 2000, y: 1800, width: 1000, height: 800))
        let inside = b.arrow(old.end(0), note.whole), alone = b.arrow(two.left.whole, archive.whole), toNote = b.arrow(archive.whole, note.whole)
        expectEqual(Set(b.lined), [Set(keys + [whole]), Set([alone]), Set([inside, toNote])])
        let plain = [b.arrow(note.whole, bare.whole), b.arrow(bare.whole, note.whole)]
        expectEqual(Set(b.drawn), Set(plain), "between a note and an open frame, as ever")
        expectEqual(b.editor.mergedShapes(for: alone)?.width, 0.8)
    },
    test("a closed frame is seen as what is in it, at any depth; an open one, a card, and any on a board with no crowd of arrows as itself alone") {
        let two = try TwoFrames(), b = two.b
        _ = two.keys(2)
        let inner = b.frame(CGRect(x: 100, y: 400, width: 250, height: 300), in: two.left), deep = b.table(at: CGPoint(x: 120, y: 500), in: inner)
        expectEqual(Set(b.editor.shapesSeen(as: two.left)), [two.orders.id, inner, deep.id])
        expectEqual(b.editor.shapesSeen(as: two.orders.id), [])
        b.h.zoom(to: 1)
        expectEqual(b.editor.shapesSeen(as: two.left), [], "close up")
        let few = try TwoFrames(isCrowded: false)
        _ = few.keys(2)
        expectEqual(few.b.editor.shapesSeen(as: few.left), [], "with no crowd")
    },
    test("from an open frame to a closed one in it, a line goes straight across from the side they are nearest on, over the outer's surface") {
        let b = try FarBoard(), outer = b.frame(CGRect(x: 0, y: 0, width: 4000, height: 3000)), inner = b.frame(CGRect(x: 600, y: 1000, width: 1000, height: 800), in: outer)
        let table = b.table(at: CGPoint(x: 1000, y: 1360), in: inner), note = b.h.add(Box(CGRect(x: 3000, y: 1200, width: 300, height: 300)))
        b.editor.put([note], in: outer)
        let out = b.arrow(table.end(0), note.whole), into = b.arrow(outer.whole, inner.whole)
        expectEqual(Set(b.lined), [Set([out]), Set([into])])
        let line = try require(b.lines.first { $0.shapes == [into] }), ends = b.ends(line)
        expect(near(ends.0.x, 0) && near(ends.1.x, 600) && near(ends.0.y, 1400) && near(ends.1.y, 1400), "\(ends)")
        let rep = renderBitmap(b.editor, size: canvas, scale: 4)
        @MainActor func gray(_ x: CGFloat, _ y: CGFloat) -> Int { pixel(rep, at: CGPoint(x: x * 0.15, y: y * 0.15), scale: 4)[0] }
        expect(gray(200, 1400) < gray(200, 1500) - 60, "drawn over the outer frame: \(gray(200, 1400)) beside \(gray(200, 1500))")
    },
    test("an arrow into frames in frames ends at the outermost closed one; at one that is open, at the closed one in it") {
        let b = try FarBoard(zoom: 0.1)
        let outer = b.frame(CGRect(x: 0, y: 0, width: 3000, height: 2400), "Outer"), inner = b.frame(CGRect(x: 1800, y: 200, width: 1000, height: 800), "Inner", in: outer)
        let table = b.table(at: CGPoint(x: 2200, y: 400), in: inner)
        let far = b.frame(CGRect(x: 5000, y: 0, width: 3000, height: 2400), "Far"), there = b.table(at: CGPoint(x: 6000, y: 1000), in: far)
        let key = b.arrow(table.end(0), there.end(1))
        expectEqual(b.ends(b.lines[0]).0.x, 3000, "the outer one's border")
        // 0.3 of the outer one is 900 by 720 of the view: open, and the inner one, 300 by 240, closed.
        b.h.zoom(to: 0.3)
        expectEqual(b.lined, [Set([key])])
        expectEqual(b.ends(b.lines[0]).0.x, 2800, "the inner one's")
    },
    test("a marked arrow is itself, whichever way: selected, lit, in a dim's light, or drawn on; the line stands for the rest and it as it did") {
        let lights = TintedOutlinesBox(), two = try TwoFrames(), keys = two.keys(3), b = two.b
        b.editor.selection = keys[1]
        expectEqual(b.drawn, [keys[1]])
        expectEqual(b.lined, [Set(keys)])
        b.editor.selection = nil
        expectEqual(b.drawn, [])
        let lit = try FarBoard(more: [Contributor(id: "lights") { $0.outlines { _ in Outlines(tinted: lights.groups) } }])
        let frames = [CGRect(x: 0, y: 0, width: 1000, height: 800), CGRect(x: 2000, y: 0, width: 1000, height: 800)].map { lit.frame($0) }
        let from = lit.table(at: CGPoint(x: 400, y: 360), in: frames[0]), to = lit.table(at: CGPoint(x: 2400, y: 360), in: frames[1])
        let some = [lit.arrow(from.end(0), to.end(0)), lit.arrow(from.end(1), to.end(1), behind: true)]
        expectEqual(lit.drawn, [])
        lights.groups = [TintedOutlines(color: .systemGreen, shapes: some)]
        expectEqual(Set(lit.drawn), Set(some))
        expectEqual(lit.lined, [Set(some)])
    },
    test("the lines follow the board: a table moved to another frame, a frame moved, an arrow bound elsewhere or deleted, and undo") {
        let two = try TwoFrames(), b = two.b, keys = two.keys(2)
        let third = b.frame(CGRect(x: 2000, y: 1200, width: 1000, height: 800), "Archive")
        expectEqual(b.lined, [Set(keys)])
        b.editor.put([two.invoices.id], in: third)
        expectEqual(b.lines.map(\.title), ["2 arrows, from Orders to Archive"])
        b.editor.undo()
        expectEqual(b.lines.map(\.title), ["2 arrows, from Orders to Billing"])
        b.editor.transact { $0.update(two.right, as: Paddock.self) { $0.props.frame = CGRect(x: 2200, y: 0, width: 1000, height: 800) } }
        expectEqual(b.ends(b.lines[0]).1.x, 2200)
        b.editor.transact { $0.delete([keys[0]]) }
        expectEqual(b.lined, [Set([keys[1]])])
        b.editor.transact { $0.update(keys[1], as: Arrow.self) { $0.props.end = .free(CGPoint(x: 1500, y: 2000)) } }
        expectEqual(b.lined, [], "bound at one end, it is itself")
        expectEqual(b.drawn, [keys[1]])
        b.editor.undo()
        expectEqual(b.lined, [Set([keys[1]])])
    },
    test("what changes while the board is seen close up is taken in as it is zoomed out from") {
        let two = try TwoFrames(zoom: 1), b = two.b
        expectEqual(b.lined, [])
        let first = two.keys(2)
        _ = renderBitmap(b.editor, size: canvas)
        b.h.zoom(to: 0.15)
        expectEqual(b.lined, [Set(first)])
        b.h.zoom(to: 1)
        _ = renderBitmap(b.editor, size: canvas)
        let more = two.keys(1)
        _ = renderBitmap(b.editor, size: canvas)
        b.h.zoom(to: 0.15)
        expectEqual(b.lined, [Set(first + more)])
        b.h.zoom(to: 1)
        _ = renderBitmap(b.editor, size: canvas)
        b.h.zoom(to: 0.15)
        expectEqual(b.lined, [Set(first + more)], "and with nothing changed, as it was")
    },
    test("a line is drawn under every card, and over a frame that holds neither of its ends fainter than beside it") {
        let two = try TwoFrames(), b = two.b
        _ = two.keys(16)
        let tail = b.ends(b.lines[0])
        expect(near(tail.0.y, tail.1.y, 1), "level: \(tail)")
        let y = tail.0.y * 0.15, scale: CGFloat = 4
        /// The line halfway along, and what is painted beside it.
        @MainActor func halfway(_ rep: NSBitmapImageRep) -> (line: CGFloat, ground: CGFloat) {
            (CGFloat(pixel(rep, at: CGPoint(x: 225, y: y), scale: scale)[0]), CGFloat(pixel(rep, at: CGPoint(x: 225, y: y + 15), scale: scale)[0]))
        }
        let plain = halfway(renderBitmap(b.editor, size: canvas, scale: scale)), own = plain.ground - (plain.ground - plain.line) / 0.95
        expect((70...95).contains(own), "a dark gray at 95% on the canvas: \(plain)")
        @MainActor func strength() -> CGFloat {
            let now = halfway(renderBitmap(b.editor, size: canvas, scale: scale))
            return (now.ground - now.line) / (now.ground - own)
        }
        // A frame between them that holds neither end: the line passes behind it.
        let between = b.frame(CGRect(x: 1300, y: 0, width: 400, height: 800))
        let faint = strength()
        expect(near(faint, 0.95 * 0.4, 0.03), "over the frame: \(faint)")
        // A card in it covers the line altogether.
        let card = b.h.add(Box(CGRect(x: 1400, y: 200, width: 200, height: 400)))
        b.editor.put([card], in: between)
        expectEqual(strength(), 0, "under the card")
    },
])

@MainActor let arrowLineTests = Suite("A line for several arrows, acted on", [
    test("the pointer on a line hovers its arrows and a click selects them all; Delete takes them, in one step") {
        let two = try TwoFrames(), b = two.b, keys = two.keys(3), (tail, tip) = b.ends(b.lines[0])
        let on = b.h.view(CGPoint(x: 1500, y: (tail.y + tip.y) / 2))
        b.h.move(to: on)
        expectEqual(b.editor.hoveredShapes, keys)
        expectEqual(b.drawn, [], "hovered, it is still one line")
        b.h.click(at: on)
        expectEqual(b.editor.selectedShapeIDs, keys)
        expectEqual(b.drawn, keys, "selected, each is itself")
        expect(b.h.key("\u{7f}"))
        expectEqual(b.lines, [])
        b.editor.undo()
        expectEqual(b.lined, [Set(keys)])
    },
    test("a marquee across a line takes its arrows; over a closed frame, none of those inside") {
        let two = try TwoFrames(), b = two.b, keys = two.keys(3)
        let other = b.table(at: CGPoint(x: 100, y: 100), in: two.left), inside = b.arrow(other.end(0), two.orders.end(0))
        b.h.press(at: b.h.view(CGPoint(x: 1400, y: -200)))
        b.h.drag(to: b.h.view(CGPoint(x: 1600, y: 1000)))
        expectEqual(b.editor.selectedShapeIDs, keys)
        b.h.release()
        b.h.press(at: b.h.view(CGPoint(x: -100, y: -100)))
        b.h.drag(to: b.h.view(CGPoint(x: 900, y: 700)))
        expect(!b.editor.selectedShapeIDs.contains(inside), "one a person can't see from here")
        expect(b.editor.selectedShapeIDs.contains(other.id))
        b.h.release()
    },
    test("with a frame selected, ⌥Tab goes to each line at it, its arrows lit, and Return selects them") {
        let two = try TwoFrames(), b = two.b, keys = two.keys(3), back = b.arrow(two.invoices.end(0), two.orders.end(0))
        let archive = b.frame(CGRect(x: 0, y: 1200, width: 1000, height: 800), "Archive"), old = b.table(at: CGPoint(x: 400, y: 1500), "old", in: archive)
        let kept = b.arrow(two.orders.end(1), old.end(0))
        @MainActor func titles(_ id: ShapeID) -> [String] { b.editor.shapeParts(of: id).filter { $0.role == .connection }.map(\.title) }
        expectEqual(Set(titles(two.left)), ["4 arrows to Billing", "Arrow to Archive"])
        expectEqual(titles(two.right), ["4 arrows from Orders"])
        expectEqual(titles(archive), ["Arrow from Orders"])
        b.editor.selection = two.right
        expect(b.h.key(.optionTab))
        expectEqual(b.editor.focusedPart?.title, "4 arrows from Orders")
        expectEqual(Set(b.drawn), Set(keys + [back]), "lit while it has the focus")
        expect(b.h.key(.escape))
        expect(b.editor.focusedPart == nil)
        expectEqual(b.editor.selectedShapeIDs, [two.right], "Escape goes back to the frame")
        expect(b.h.key(.optionTab))
        expect(b.h.key("\r"))
        expectEqual(Set(b.editor.selectedShapeIDs), Set(keys + [back]))
        b.h.zoom(to: 1)
        expectEqual(titles(two.right), [], "close up there is no line")
        _ = kept
    },
    test("VoiceOver hears a line as its arrows, once, and none of what is left out") {
        let two = try TwoFrames(), b = two.b, keys = two.keys(12)
        let other = b.table(at: CGPoint(x: 100, y: 100), in: two.left)
        b.arrow(other.end(0), two.orders.end(0))
        let heard = b.editor.accessibleShapes(limit: 500).filter { b.editor.document[$0]?.kind == Arrow.kind }
        expectEqual(heard, [keys[0]])
        expectEqual(b.editor.mergedShapes(spokenBy: keys[0])?.title, "12 arrows, from Orders to Billing")
    },
])

/// Cards in a column in view, and as many out of it to the right, with an arrow from each to its other; a view of 1000 by 800 at 100%.
@MainActor private struct Crowd {
    let b: FarBoard
    /// Arrows from a card in view to one out of it, and one that only crosses the view.
    let leading: [ShapeID], crossing: ShapeID, inside: ShapeID
    init(_ count: Int) throws {
        let b = try FarBoard(zoom: 1, isCrowded: false)
        self.b = b
        func end(_ rect: CGRect) -> ArrowTerminal { b.h.add(Box(rect)).whole }
        leading = (0..<count).map { index -> ShapeID in
            let y = 10 + CGFloat(index) * 780 / CGFloat(max(count, 1))
            return b.arrow(end(CGRect(x: 20, y: y, width: 40, height: 6)), end(CGRect(x: 3000, y: y, width: 40, height: 6)))
        }
        crossing = b.arrow(end(CGRect(x: -140, y: 793, width: 40, height: 6)), end(CGRect(x: 3000, y: 793, width: 40, height: 6)))
        inside = b.arrow(end(CGRect(x: 100, y: 2, width: 20, height: 6)), end(CGRect(x: 900, y: 2, width: 20, height: 6)))
    }

    /// How dark an arrow is at `x` of the view, on its own line: 0 for the canvas, 1 for black.
    func ink(_ rep: NSBitmapImageRep, of arrow: ShapeID, atX x: CGFloat) throws -> CGFloat {
        let geometry = try require(b.editor.arrowGeometry(of: arrow))
        // Between `inside` and the first of the arrows that lead out.
        let level = pixel(rep, at: CGPoint(x: x, y: geometry.start.y), scale: 2)[0], ground = pixel(rep, at: CGPoint(x: 500, y: 8.5), scale: 2)[0]
        return 1 - CGFloat(level) / CGFloat(ground)
    }
}

@MainActor let arrowCrowdTests = Suite("Arrows that lead out of the view", [
    test("up to twenty of them are drawn as ever, those that only cross the view too") {
        let c = try Crowd(19), drawn = renderBitmap(c.b.editor, size: canvas, scale: 2)
        expect(c.b.drawn.contains(c.crossing))
        let start = try c.ink(drawn, of: c.leading[3], atX: 100), far = try c.ink(drawn, of: c.leading[3], atX: 950)
        expect(start > 0.6 && near(start, far, 0.02), "as strong all the way: \(start), \(far)")
    },
    test("among sixty or more, one fades out of the view from its end in it, and one that only crosses isn't drawn or hit") {
        let c = try Crowd(64), drawn = renderBitmap(c.b.editor, size: canvas, scale: 2)
        let start = try c.ink(drawn, of: c.leading[3], atX: 75), middle = try c.ink(drawn, of: c.leading[3], atX: 170), far = try c.ink(drawn, of: c.leading[3], atX: 700)
        expect(start > 0.6 && middle < start * 0.9 && middle > start * 0.55 && far < start * 0.2 && far > 0.02, "\(start), \(middle), \(far)")
        expect(!c.b.drawn.contains(c.crossing))
        expectEqual(c.b.editor.shape(at: CGPoint(x: 500, y: 796)), nil)
        let inside = try c.ink(drawn, of: c.inside, atX: 500)
        expect(inside > 0.6, "one with both ends in view as ever: \(inside)")
        c.b.editor.selectedShapeIDs = [c.crossing, c.leading[3]]
        let marked = renderBitmap(c.b.editor, size: canvas, scale: 2)
        expect(c.b.drawn.contains(c.crossing), "selected, it is drawn")
        let whole = try c.ink(marked, of: c.leading[3], atX: 700)
        expect(whole > 0.3, "and one that fades is whole: \(whole)")
    },
    test("a marquee keeps the arrows it has taken as the view scrolls on, both their ends out of it, and lets go of those it no longer covers") {
        let b = try FarBoard(zoom: 1, isCrowded: false), cards = [20, 6000].map { b.h.add(Box(CGRect(x: $0, y: 40, width: 200, height: 720))) }
        func end(_ card: Int, _ index: Int) -> ArrowTerminal {
            .bound(ArrowBinding(shapeID: cards[card], normalizedAnchor: CGPoint(x: 1 - Double(card), y: 0.02 + Double(index) * 0.0138), isPrecise: true, isExact: true))
        }
        let arrows = (0..<70).map { b.arrow(end(0, $0), end(1, $0)) }
        b.h.press(at: CGPoint(x: 500, y: 10))
        b.h.drag(to: CGPoint(x: 700, y: 790))
        expectEqual(Set(b.editor.selectedShapeIDs), Set(arrows))
        b.editor.camera = Camera(origin: CGPoint(x: 2500, y: 0), zoom: 1)
        b.h.drag(to: CGPoint(x: 710, y: 790))
        expectEqual(Set(b.editor.selectedShapeIDs), Set(arrows), "neither end of any in view")
        expectEqual(Set(b.drawn), Set(arrows))
        b.h.drag(to: CGPoint(x: 710, y: 400))
        let half = arrows.filter { b.editor.arrowGeometry(of: $0).map { $0.start.y < 400 } ?? false }
        expect((30...40).contains(half.count), "\(half.count)")
        expectEqual(Set(b.editor.selectedShapeIDs), Set(half))
        b.h.release()
        expectEqual(Set(b.drawn), Set(half), "the others are gone from the crowd's middle")
    },
    test("between the two it comes in by degrees, and as the camera moves an arrow an end of which comes into view does too") {
        var last: CGFloat = 2
        for count in [20, 30, 40, 50, 62] {
            let c = try Crowd(count), far = try c.ink(renderBitmap(c.b.editor, size: canvas, scale: 2), of: c.leading[3], atX: 700)
            expect(far < last, "\(count): \(far), under \(last)")
            last = far
        }
        let c = try Crowd(64)
        var strengths: [CGFloat] = []
        // The crossing arrow's start, at -100, comes into view as the camera goes left, the others' starts in view all along.
        for x: CGFloat in [-40, -62, -74, -86, -98, -115] {
            c.b.editor.camera = Camera(origin: CGPoint(x: x, y: 0), zoom: 1)
            strengths.append(try c.ink(renderBitmap(c.b.editor, size: canvas, scale: 2), of: c.crossing, atX: 24))
        }
        expectEqual(strengths, strengths.sorted(), "stronger the nearer its end is: \(strengths)")
        expect(strengths.first! < 0.1 && strengths.last! > 0.6, "\(strengths)")
        expect(zip(strengths, strengths.dropFirst()).allSatisfy { $1 - $0 < 0.45 }, "by degrees: \(strengths)")
    },
])
