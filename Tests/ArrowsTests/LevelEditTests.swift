import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import Colors
import CoreGraphics
import Geometry
import TestKit
import Titles

// What a commit costs a board seen from afar, and that what it leaves is what the board would have been drawn as from the start: the
// lines follow a commit by the arrows it touched alone (`ArrowJoins`, `ArrowLineLayout`), so each is held against an editor that has
// just opened the same board.

/// A small seeded generator (SplitMix64), so the run is the same each time.
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// How a board is drawn from afar: its lines, and the arrows drawn as themselves.
private struct Look: Equatable {
    struct Line: Equatable {
        let arrows: [ShapeID]
        let path: CGPath
        let width: CGFloat
        let title: String?
    }
    let lines: [Line]
    let drawn: [ShapeID]

    @MainActor init(_ editor: CanvasEditor) {
        let all = editor.shapeBounds.insetBy(dx: -1000, dy: -1000)
        lines = editor.mergedShapes(in: all).map { Line(arrows: $0.shapes, path: $0.path, width: $0.width, title: $0.title) }
        drawn = editor.paintOrder(in: all).filter { $0.kind == Arrow.kind }.map(\.id)
    }
}

/// Six frames of six tables, two of the frames in a seventh, and a hundred and fifty arrows between the tables' rows, tables and frames.
@MainActor private final class Edits {
    let b: FarBoard
    var random: Seeded
    var editor: CanvasEditor { b.editor }
    private var rows: [ShapeID: FarBoard.Table] = [:]

    init(seed: UInt64) throws {
        b = try FarBoard(zoom: 0.12, isCrowded: false)
        random = Seeded(state: seed)
        let outer = b.frame(CGRect(x: 0, y: 0, width: 5000, height: 2400), "outer")
        for index in 0..<6 {
            let origin = CGPoint(x: CGFloat(index % 3) * 2400 + 100, y: CGFloat(index / 3) * 3000 + 100)
            let frame = b.frame(CGRect(origin: origin, size: CGSize(width: 1800, height: 1400)), "frame \(index)", in: index < 2 ? outer : nil)
            for place in 0..<6 {
                let at = CGPoint(x: origin.x + 100 + CGFloat(place % 3) * 560, y: origin.y + 200 + CGFloat(place / 3) * 600)
                let table = b.table(at: at, "table \(index) \(place)", in: frame)
                rows[table.id] = table
            }
        }
        for _ in 0..<150 { connect() }
    }

    /// The shapes of a kind that are on the board now, back to front.
    private func all(_ kind: ShapeKind) -> [ShapeID] { editor.document.shapes.filter { $0.kind == kind }.map(\.id) }
    private func one(_ kinds: ShapeKind...) -> ShapeID? { kinds.flatMap(all).randomElement(using: &random) }
    private func contents(of id: ShapeID) -> [ShapeID] { editor.document.descendants(of: id, containingKinds: editor.registry.containingKinds) }
    private func chance(_ of: Int) -> Bool { Int.random(in: 0..<of, using: &random) == 0 }

    /// An end at a row of a table, at one as a whole, or at a frame.
    private func end() -> ArrowTerminal? {
        if chance(8), let frame = one(Paddock.kind) { return FarBoard.Table(id: frame, rows: []).end() }
        guard let id = one(Roster.kind), let table = rows[id] else { return nil }
        return table.end(chance(2) ? nil : Int.random(in: 0..<3, using: &random))
    }
    private func connect() {
        guard let start = end(), let end = end() else { return }
        b.arrow(start, end, startArrowhead: chance(4), endArrowhead: !chance(4))
    }

    /// One thing done to the board, or a look at it from another distance, and what it was.
    func step() -> String {
        func by(_ range: ClosedRange<CGFloat>) -> CGFloat { CGFloat.random(in: range, using: &random) }
        switch Int.random(in: 0..<18, using: &random) {
        case 0:
            _ = b.frame(CGRect(x: by(-2000...8000), y: by(-2000...6000), width: by(300...2000), height: by(300...2000)), "new")
            return "an empty frame"
        case 1:
            let frame = one(Paddock.kind), table = b.table(at: CGPoint(x: by(0...7000), y: by(0...5000)), "added", in: chance(3) ? nil : frame)
            rows[table.id] = table
            return "a table"
        case 2:
            for _ in 0..<3 { connect() }
            return "three arrows"
        case 3:
            guard let id = one(Roster.kind, Arrow.kind, Arrow.kind) ?? one(Paddock.kind) else { return "" }
            editor.transact { $0.delete([id]) }
            return "a delete"
        case 4:
            guard chance(2), let id = one(Paddock.kind) else { return "" }
            editor.transact { $0.delete([id]) }
            return "a frame deleted"
        case 5, 6:
            guard let id = one(Roster.kind) else { return "" }
            let size = CGSize(width: by(20...400), height: by(20...400))
            editor.transact { $0.update(id, as: Roster.self) { $0.props.frame.size = size } }
            return "a table resized"
        case 7:
            guard let id = one(Paddock.kind) else { return "" }
            let size = CGSize(width: by(400...4000), height: by(400...3000))
            editor.transact { $0.update(id, as: Paddock.self) { $0.props.frame.size = size } }
            return "a frame resized"
        case 8, 9:
            guard let id = one(Roster.kind, Paddock.kind) else { return "" }
            let held = Set([id] + contents(of: id)), delta = CGPoint(x: by(-1500...1500), y: by(-1500...1500))
            editor.transact { $0.translate(held, by: delta) }
            return "a shape moved"
        case 10, 11:
            let frame = chance(4) ? nil : one(Paddock.kind)
            guard let id = one(Roster.kind, Roster.kind, Paddock.kind), id != frame, frame.map(contents(of: id).contains) != true else { return "" }
            editor.put([id], in: frame)
            return "a shape in another frame"
        case 12:
            guard let id = one(Arrow.kind, Paddock.kind, Roster.kind) else { return "" }
            let isUp = chance(2)
            editor.transact { if isUp { $0.bringToFront(id) } else { $0.sendToBack(id) } }
            return "a shape restacked"
        case 13:
            guard let id = one(Arrow.kind), let end = end() else { return "" }
            let isHeaded = chance(2)
            editor.transact { $0.update(id, as: Arrow.self) { ($0.props.end, $0.props.startArrowhead) = (end, isHeaded) } }
            return "an arrow bound elsewhere"
        case 14:
            let color = [ShapeColor.blue, .red].randomElement(using: &random)
            editor.setColor(color, of: Array(Set((0..<20).compactMap { _ in one(Arrow.kind) })))
            return "arrows colored"
        case 15:
            editor.undo()
            return "undone"
        default:
            let zoom = [0.05, 0.08, 0.12, 0.12, 0.2, 0.3, 1].randomElement(using: &random)
            editor.camera = Camera(origin: CGPoint(x: by(-3000...2000), y: by(-2000...2000)), zoom: zoom ?? 1)
            return "seen from elsewhere"
        }
    }

    /// An editor that has just opened the board as it is, seen as it is.
    func opened() throws -> CanvasEditor {
        let fresh = try FarBoard(zoom: editor.camera.zoom, isCrowded: false, document: editor.document).h.editor
        fresh.camera = editor.camera
        return fresh
    }
}

/// How far apart what two editors draw is, in the channel it is furthest in.
@MainActor private func difference(_ one: CanvasEditor, _ other: CanvasEditor) -> Int {
    let size = FarBoard.view
    return largestDifference(renderBitmap(one, size: size), renderBitmap(other, size: size), in: CGRect(origin: .zero, size: size))
}

@MainActor let arrowLevelEditTests = Suite("Arrows seen from afar, as the board is edited", [
    test("whatever is done to the board, its lines are those of the board as it is, opened now") {
        for seed in [1, 2] as [UInt64] {
            let edits = try Edits(seed: seed)
            var done: [String] = [], linesSeen = 0
            for index in 0..<90 {
                done.append(edits.step())
                // Asked after every step, so each is followed by itself.
                let here = Look(edits.editor)
                linesSeen += here.lines.count
                guard index % 3 == 0 else { continue }
                let opened = try edits.opened(), there = Look(opened), at = "seed \(seed), step \(index), after \(done.suffix(6))"
                expect(here.lines == there.lines, "\(at): \(here.lines.count) lines, not \(there.lines.count)")
                expect(here.drawn == there.drawn, "\(at): \(here.drawn.count) arrows, not \(there.drawn.count)")
                guard here == there else { break }
                if index % 9 == 0 { expectEqual(difference(edits.editor, opened), 0, "\(at), drawn") }
            }
            expect(linesSeen > 500, "the board had lines: \(linesSeen)")
        }
    },
    test("a line that has been drawn is drawn anew where a frame under it comes, goes, moves or is restacked, and where its arrows change color") {
        let edits = try Edits(seed: 5), b = edits.b, editor = b.editor
        /// Drawn before and after, and then as the board is, opened now.
        @MainActor func check(_ what: String, _ change: () throws -> Void) throws {
            let was = renderBitmap(editor, size: FarBoard.view)
            try change()
            let now = renderBitmap(editor, size: FarBoard.view)
            expect(largestDifference(was, now, in: CGRect(origin: .zero, size: FarBoard.view)) > 0, "\(what) shows")
            expectEqual(difference(editor, try edits.opened()), 0, what)
        }
        var one = ShapeID(), other = ShapeID()
        try check("a frame between two columns of them") { one = b.frame(CGRect(x: 1950, y: 0, width: 300, height: 5000), "one") }
        try check("another over part of it") { other = b.frame(CGRect(x: 2100, y: 1000, width: 300, height: 3000), "other") }
        try check("the first in front of it") { editor.transact { $0.bringToFront(one) } }
        try check("moved down") { editor.transact { $0.translate([one], by: CGPoint(x: 0, y: 2000)) } }
        try check("deleted") { editor.transact { $0.delete([one, other]) } }
        try check("the arrows red") { editor.setColor(.red, of: editor.document.shapes.filter { $0.kind == Arrow.kind }.map(\.id)) }
        try check("undone") { editor.undo() }
        // With the board wider, the frame that holds two is closed. A line from it to one that holds none is curved, and to one that does straight.
        try check("a table far away") { _ = b.table(at: CGPoint(x: 8000, y: 6000)) }
        try check("a frame put in the frame a line ends at") {
            let frame = try require(editor.document.shapes.first { $0[TitleProperty.self] == "frame 5" }).id
            _ = b.frame(CGRect(x: 4950, y: 4300, width: 300, height: 200), "inner", in: frame)
        }
    },
    test("a commit groups the arrows it touched and lays the lines at what it touched: none for a shape no arrow has to do with") {
        let edits = try Edits(seed: 4), editor = edits.editor, lines = Look(editor).lines.count, arrows = 150
        expect(lines > 8, "\(lines) lines")
        /// How many arrows were grouped and lines laid for what was done.
        @MainActor func work(_ done: () -> Void) -> [Int] {
            let before = [editor.arrowsGrouped, editor.arrowLinesLaid]
            done()
            _ = Look(editor)
            return zip([editor.arrowsGrouped, editor.arrowLinesLaid], before).map(-)
        }
        expectEqual(work { _ = edits.b.frame(CGRect(x: 9000, y: 0, width: 400, height: 300), "aside") }, [0, 0], "an empty frame added")
        let aside = edits.b.table(at: CGPoint(x: 9000, y: 1000), "aside"), inside = try require(edits.editor.document.shapes.first { $0.kind == Roster.kind })
        expectEqual(work { editor.transact { $0.delete([aside.id]) } }, [0, 0], "a table nothing is at, deleted")
        expectEqual(work { editor.transact { $0.bringToFront(inside.id) } }, [0, 0], "a table restacked")
        let resized = work { editor.transact { $0.update(inside.id, as: Roster.self) { $0.props.frame.size.width += 40 } } }
        expectEqual(resized, [0, 0], "a table with arrows, in a closed frame, wider")
        let one = try require(editor.document.shapes.last { $0.kind == Arrow.kind && editor.isLeftOut($0.id) }).id
        let deleted = work { editor.transact { $0.delete([one]) } }
        expect(deleted[0] == 1 && deleted[1] < lines, "an arrow deleted: \(deleted) of \(arrows) arrows and \(lines) lines")
        let frame = try require(editor.holder(of: inside.id))
        let moved = work { editor.transact { $0.update(frame, as: Paddock.self) { $0.props.frame.size.width += 100 } } }
        expect(moved[0] == 0 && moved[1] > 0 && moved[1] < lines, "a frame made wider: \(moved) of \(arrows) arrows and \(lines) lines")
        let rehoused = work { editor.put([inside.id], in: nil) }
        expect(rehoused[0] > 0 && rehoused[0] < arrows / 4, "a table taken out of its frame: \(rehoused) of \(arrows) arrows and \(lines) lines")
    },
])
