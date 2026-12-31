import AppKit
import Adornments
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import CoreGraphics
import Draw
import Geometry
import Selection
import TestKit

// A kind that joins anything (Connections' `joinsAnything`), with real arrows: a drag to it or from it is a plain arrow where the two
// share no channel, at the row the pointer is on where rows stand alone, or at the shape as a whole on the line it has of its own,
// where the arrow is drawn level. One drawn the way round its relation doesn't go is offered it, and a pick turns the arrow around.
// Dockets (CanvasTesting) stand in for APIs: their rows start two titled channels that boxes take.

private enum Ships {}
extension Ships: Channel {
    static let id: ChannelID = "ships"
    static var title: String? { "ships" }
    static var isOnEveryChannel: Bool { false }
}

private enum Holds {}
extension Holds: Channel {
    static let id: ChannelID = "holds"
    static var title: String? { "holds" }
    static var isOnEveryChannel: Bool { false }
}

/// What dockets do to one another, taken on their rows and as wholes, as a class's calls are; its title goes without saying on a line.
private enum Asks {}
extension Asks: Channel {
    static let id: ChannelID = "asks"
    static var title: String? { "asks" }
    static var isSaidOnLine: Bool { false }
    static var isOnEveryChannel: Bool { false }
}

/// Boxes A (80, 80) and B take what a docket's rows ship and hold; a disc takes neither. The docket is right of A, where B is in
/// `PortBoard`: its line 30 tall, three rows of 20 under it.
@MainActor private struct DocketBoard {
    let h: EditorHarness
    let a: ShapeID, disc: ShapeID, docket: ShapeID
    let rows = ["one", "two", "three"].map { RosterRow(name: $0) }
    static let frame = CGRect(x: 460, y: 100, width: 200, height: 90)

    init(more: [any CanvasPlugin] = []) throws {
        _ = NSApplication.shared
        let ties = Contributor(id: "dockets-ties") { registrar in
            registrar.channel(Ships.self)
            registrar.channel(Holds.self)
            registrar.partPorts(Docket.self, on: Ships.self, role: .source)
            registrar.partPorts(Docket.self, on: Holds.self, role: .source)
            registrar.ports(Box.self, on: Ships.self, role: .target)
            registrar.ports(Box.self, on: Holds.self, role: .target)
            registrar.joinsAnything(Docket.self)
        }
        h = try EditorHarness(plugins: PortBoard.plugins(more: [DocketsPlugin(), ties, ConnectionPillsPlugin(), DrawPlugin(), PortEdgesPlugin()] + more))
        h.editor.viewportDidResize(to: CGSize(width: 1400, height: 1000))
        a = h.add(Box(boxA))
        disc = h.add(Disc(discC))
        docket = h.add(Docket(Self.frame, rows: rows))
        h.editor.undoHistory.seal()
    }

    static var line: CGPoint { CGPoint(x: frame.midX, y: frame.minY + Docket.head / 2) }
    static func row(_ index: Int) -> CGPoint { let rect = Docket.row(index, in: frame); return CGPoint(x: rect.midX, y: rect.midY) }

    var arrows: [ShapeRecord<Arrow>] { h.editor.document.shapes.compactMap { $0.typed(as: Arrow.self) } }
    func arrow(_ id: ShapeID) -> ShapeRecord<Arrow>? { h.editor.document[id]?.typed(as: Arrow.self) }

    /// From A's right dot to `point`, or to each of `points` on the way.
    func drag(through points: CGPoint..., release: Bool = true) {
        h.move(to: CGPoint(x: boxA.midX, y: boxA.midY))
        h.move(to: aRightDot)
        h.press()
        for point in points { h.drag(to: point, speed: fast) }
        if release { h.release() }
    }

    var offered: [String] { h.editor.menuToPopUp?.menu.items.map { $0.isSeparatorItem ? "" : $0.title } ?? [] }
    func pick(_ index: Int) throws { try require(h.editor.menuToPopUp).menu.performActionForItem(at: index) }
}

@MainActor let plainArrowTests = Suite("Plain arrows to a kind that joins anything", [
    test("a drag onto the line it has of its own ends on the shape as a whole, on no channel, drawn level at that line; onto a row, on the row") {
        let board = try DocketBoard()
        board.drag(through: DocketBoard.line)
        let whole = try require(board.arrows.last)
        expectEqual(whole[ChannelProperty.self], nil)
        expectEqual(whole.props.end.binding?.address, PartAddress(board.docket))
        expectEqual(whole.props.end.binding?.isPrecise, false, "wherever along the line it's let go")
        expectEqual(board.h.editor.undoHistory.undoName, "Add Arrow")
        expectEqual(board.offered, [], "nothing to mean")
        let geometry = try require(board.h.editor.arrowGeometry(of: whole.id))
        expect(geometry.levelBody != nil, "a level curve")
        expectClose(geometry.visiblePoint(at: .end), CGPoint(x: DocketBoard.frame.minX, y: DocketBoard.line.y), within: 14)
        board.h.editor.undo()
        board.drag(through: DocketBoard.row(1))
        let atRow = try require(board.arrows.last)
        expectEqual(atRow.props.end.binding?.address, PartAddress(board.docket, part: board.rows[1].id))
        expectEqual(atRow[ChannelProperty.self], nil)
    },
    test("an end a shape takes as a whole, at the line it has of its own, has nothing drawn inside it when the arrow is selected") {
        let board = try DocketBoard()
        board.drag(through: DocketBoard.line)
        let id = try require(board.arrows.last?.id), size = CGSize(width: 700, height: 620)
        let inside = DocketBoard.frame.insetBy(dx: 20, dy: 4)
        let plain = renderBitmap(board.h.editor, size: size)
        board.h.editor.selection = id
        board.h.editor.session = IdleSession()                          // no handles
        expectEqual(changedPixels(plain, renderBitmap(board.h.editor, size: size), in: inside), 0)
    },
    test("slowly too: an end let go on the line is at the line, never a spot of it") {
        let board = try DocketBoard()
        board.h.move(to: CGPoint(x: boxA.midX, y: boxA.midY))
        board.h.move(to: aRightDot)
        board.h.press()
        board.h.drag(to: CGPoint(x: 440, y: 115), speed: fast)
        board.h.drag(to: CGPoint(x: 480, y: 112), speed: slow)
        board.h.release()
        expectEqual(board.arrows.last?.props.end.binding?.isPrecise, false)
    },
    test("the row lit on the way is lit no more once the pointer is on the line, and lit again back on a row") {
        let board = try DocketBoard()
        board.drag(through: DocketBoard.row(2), release: false)
        expectEqual(board.h.editor.hintedPart, board.rows[2].id)
        board.h.drag(to: DocketBoard.line, speed: fast)
        expectEqual(board.h.editor.hintedShapeID, board.docket)
        expectEqual(board.h.editor.hintedPart, nil, "the docket as a whole")
        board.h.drag(to: DocketBoard.row(0), speed: fast)
        expectEqual(board.h.editor.hintedPart, board.rows[0].id)
        board.h.release()
    },
    test("a plain arrow's end is re-aimed the same: from the line onto a row, and back") {
        let board = try DocketBoard()
        board.drag(through: DocketBoard.line)
        let id = try require(board.arrows.last?.id), editor = board.h.editor
        @MainActor func reaim(to point: CGPoint) throws {
            editor.selection = id
            // Its end's handle, at its tip, pressed on the docket's side of it, clear of the row's dot.
            board.h.move(to: try require(editor.arrowGeometry(of: id)).visiblePoint(at: .end) + CGPoint(x: 4, y: 0))
            board.h.press()
            board.h.drag(to: point, speed: fast)
            board.h.release()
        }
        try reaim(to: DocketBoard.row(1))
        expectEqual(board.arrow(id)?.props.end.binding?.address, PartAddress(board.docket, part: board.rows[1].id))
        try reaim(to: DocketBoard.line)
        expectEqual(board.arrow(id)?.props.end.binding?.address, PartAddress(board.docket))
        expectEqual(board.arrow(id)?.props.end.binding?.isPrecise, false)
    },
    test("by the keys, ↑ ↓ on an end step between the line, the docket as a whole, and its rows, each the other's way back; ← → leave it") {
        let board = try DocketBoard(), editor = board.h.editor
        board.drag(through: DocketBoard.line)
        let id = try require(board.arrows.last?.id), whole = try require(board.arrow(id)?.props.end)
        editor.selectedShapeIDs = [id]
        for _ in 0..<4 where editor.focusedPart?.title != "End" { _ = board.h.key(Chord.optionBackTab) }
        expectEqual(editor.focusedPart?.title, "End")
        @MainActor func press(_ chord: Chord) { _ = board.h.key(chord) }
        press(.down)
        expectEqual(board.arrow(id)?.props.end.binding?.address, PartAddress(board.docket, part: board.rows[0].id))
        press(.down)
        press(.up)
        expectEqual(board.arrow(id)?.props.end.binding?.address, PartAddress(board.docket, part: board.rows[0].id))
        press(.up)
        expectEqual(board.arrow(id)?.props.end, whole, "back at the line")
        press(.up)
        press(.right)
        expectEqual(board.arrow(id)?.props.end, whole)
    },
    test("drawn to a row the way its relations don't go, the arrow is plain and offered them; a pick turns it around, the same arrow where it ran, in one step") {
        let board = try DocketBoard(), editor = board.h.editor, start = editor.document
        board.drag(through: DocketBoard.row(1))
        let drawn = try require(board.arrows.last)
        expectEqual(drawn[ChannelProperty.self], nil)
        expectEqual(board.offered, ["ships", "holds", "", "Plain arrow"])
        try board.pick(1)
        let turned = try require(board.arrow(drawn.id))
        expectEqual(board.arrows.count, 1)
        expectEqual(turned[ChannelProperty.self], Holds.id)
        expectEqual([turned.props.start.binding?.address, turned.props.end.binding?.address], [PartAddress(board.docket, part: board.rows[1].id), PartAddress(board.a)])
        expect(!turned.props.startArrowhead && turned.props.endArrowhead, "its head at the box")
        expectEqual(editor.undoHistory.undoName, ConnectionsStyle.changeRelation)
        expectEqual(editor.adornmentFrames(of: drawn.id).map(\.label.text), ["holds"])
        editor.undo()
        expectEqual(board.arrow(drawn.id)?.props, drawn.props, "one Undo: as it was drawn")
        editor.undo()
        expectEqual(editor.document, start)
    },
    test("a bent arrow turned around stays where it runs: its bend the other way, its label as far from the other end") {
        let board = try DocketBoard(), editor = board.h.editor
        var bent = ShapeRecord(Arrow(start: binding(board.a), end: binding(board.disc), bend: 40))
        bent.props.labelPosition = 0.25
        editor.transact { $0.insert(bent) }
        let turned = try require(editor.registry.connection(ConnectionRequest(from: board.disc, to: board.a), existing: AnyShapeRecord(bent), in: editor.shapeContext)?
            .typed(as: Arrow.self))
        expectEqual([turned.props.start.binding?.shapeID, turned.props.end.binding?.shapeID], [board.disc, board.a])
        expectEqual(turned.props.bend, -40)
        expectEqual(turned.props.labelPosition, 0.75)
        let before = try require(editor.arrowGeometry(of: bent.id))
        editor.transact { $0.update(bent.id) { $0 = AnyShapeRecord(turned) } }
        // But for its head's gap, at the other end now.
        expectClose(try require(editor.arrowGeometry(of: bent.id)).middle, before.middle, within: 14)
        // Asked for as it runs, it's as it was.
        expectEqual(editor.registry.connection(ConnectionRequest(from: board.disc, to: board.a), existing: AnyShapeRecord(turned), in: editor.shapeContext)?
            .typed(as: Arrow.self)?.props, turned.props)
    },
    test("Plain arrow keeps it as drawn; a pick gone stale changes nothing: the arrow on a channel, or gone") {
        let board = try DocketBoard(), editor = board.h.editor
        board.drag(through: DocketBoard.row(0))
        let id = try require(board.arrows.last?.id), menu = try require(editor.menuToPopUp).menu
        let drawn = editor.document
        menu.performActionForItem(at: menu.items.count - 1)
        expectEqual(editor.document, drawn, "Plain arrow")
        menu.performActionForItem(at: 0)
        let shipped = editor.document
        menu.performActionForItem(at: 1)
        expectEqual(editor.document, shipped, "on a channel already")
        editor.transact("Delete") { $0.delete([id]) }
        let gone = editor.document
        menu.performActionForItem(at: 0)
        expectEqual(editor.document, gone, "deleted")
    },
    test("a pick the ends take no more, or a rule refuses, changes nothing and shakes") {
        let board = try DocketBoard(), editor = board.h.editor
        board.drag(through: DocketBoard.row(0))
        let id = try require(board.arrows.last?.id), menu = try require(editor.menuToPopUp).menu
        // Its start on the disc, which takes neither.
        editor.transact("Move Arrow End") { $0.update(id, as: Arrow.self) { $0.props.start = binding(board.disc) } }
        let before = editor.document
        menu.performActionForItem(at: 0)
        expectEqual(editor.document, before)
        expect(editor.service(RefusalShake.self)?.isShaking == true)
        expectEqual(editor.undoHistory.undoName, "Move Arrow End")
        // A rule that keeps arrows on the holds off dockets: refused whole.
        let rule = Contributor(id: "no-holds") { $0.arrowBindingRule { $0.arrow[ChannelProperty.self] != Holds.id } }
        let ruled = try DocketBoard(more: [rule])
        ruled.drag(through: DocketBoard.row(0))
        let drawn = ruled.h.editor.document
        try ruled.pick(1)
        expectEqual(ruled.h.editor.document, drawn)
        expect(ruled.h.editor.service(RefusalShake.self)?.isShaking == true)
    },
    test("a shape the relations don't reach is joined plainly and offered nothing; ⌘L on two gives what a drag gives") {
        let board = try DocketBoard(), editor = board.h.editor
        editor.connect([board.disc, board.docket])
        expectEqual(board.arrows.last?[ChannelProperty.self], nil)
        expectEqual(board.arrows.last?.props.end.binding?.address, PartAddress(board.docket))
        expectEqual(board.offered, [])
        editor.undo()
        // To a row by name, the wrong way round: plain, and offered.
        let made = try require(editor.connect(ConnectEnd(board.a), to: ConnectEnd(board.docket, part: board.rows[2].id)))
        expectEqual(board.arrow(made)?[ChannelProperty.self], nil)
        expectEqual(board.offered, ["ships", "holds", "", "Plain arrow"])
        try board.pick(0)
        expectEqual(board.arrow(made)?.props.start.binding?.address, PartAddress(board.docket, part: board.rows[2].id))
        // A row and its own docket as a whole: no connection, by either.
        let count = board.arrows.count
        expectEqual(editor.connect(ConnectEnd(board.docket, part: board.rows[0].id), to: ConnectEnd(board.docket)), nil)
        expectEqual(board.arrows.count, count)
    },
    test("moved alone, an arrow at a shape's line stays at it, as one at a row does; its free end goes with the pointer") {
        let board = try DocketBoard(), editor = board.h.editor
        let arrow = ShapeRecord(Arrow(start: .free(CGPoint(x: 300, y: 600)), end: binding(board.docket)))
        editor.transact { $0.insert(arrow) }
        let body = try require(editor.arrowGeometry(of: arrow.id)).bodyPoints(), on = body[body.count / 4]
        board.h.move(to: on)
        board.h.press()
        board.h.drag(to: on + CGPoint(x: -60, y: 50), speed: fast)
        board.h.release()
        let moved = try require(board.arrow(arrow.id))
        expectEqual(moved.props.end.binding, arrow.props.end.binding, "still the docket as a whole")
        let start: CGPoint? = if case .free(let point) = moved.props.start { point } else { nil }
        expectClose(try require(start, "its start is free"), CGPoint(x: 240, y: 650), within: 8)
    },
    test("a channel a kind takes on its rows and as a whole: a drag from a row onto another's line is on it, drawn level at that line; re-aimed onto a row and back it stays on it; by the keys too") {
        let asks = Contributor(id: "asks") { registrar in
            registrar.channel(Asks.self)
            registrar.partPorts(Docket.self, on: Asks.self)
            registrar.ports(Docket.self, on: Asks.self)
        }
        let board = try DocketBoard(more: [asks]), h = board.h, editor = h.editor
        let far = CGRect(x: 800, y: 300, width: 200, height: 90), farRows = ["x", "y"].map { RosterRow(name: $0) }
        let other = h.add(Docket(far, rows: farRows)), bare = h.add(Docket(CGRect(x: 800, y: 600, width: 200, height: 30), rows: []))
        func line(_ frame: CGRect) -> CGPoint { CGPoint(x: frame.midX, y: frame.minY + Docket.head / 2) }
        let start = DocketBoard.row(1), dot = CGPoint(x: DocketBoard.frame.maxX + 12, y: start.y)
        @MainActor func drag(to point: CGPoint) throws -> ShapeRecord<Arrow> {
            h.move(to: start)
            h.move(to: dot)
            h.press()
            h.drag(to: point, speed: fast)
            h.release()
            return try require(board.arrows.last)
        }
        // Three titled channels leave its rows; only this one is a docket's to take, so nothing asks.
        let whole = try drag(to: line(far))
        expectEqual(whole[ChannelProperty.self], Asks.id)
        expectEqual(whole.props.end.binding?.address, PartAddress(other))
        expectEqual(whole.props.start.binding?.address, PartAddress(board.docket, part: board.rows[1].id))
        expectEqual(board.offered, [])
        expectClose(try require(editor.arrowGeometry(of: whole.id)).visiblePoint(at: .end), CGPoint(x: far.minX, y: line(far).y), within: 14)
        expectEqual(editor.adornmentFrames(of: whole.id).map(\.label.text), [], "its title goes without saying on one line")
        expect(editor.accessibleDescription(of: whole.id)?.label.contains("asks") == true, "VoiceOver says it")
        @MainActor func reaim(to point: CGPoint) throws {
            editor.selection = whole.id
            h.move(to: try require(editor.arrowGeometry(of: whole.id)).visiblePoint(at: .end) + CGPoint(x: 4, y: 0))
            h.press()
            h.drag(to: point, speed: fast)
            h.release()
        }
        let row = Docket.row(1, in: far).center
        try reaim(to: row)
        expectEqual(board.arrow(whole.id)?.props.end.binding?.address, PartAddress(other, part: farRows[1].id))
        try reaim(to: line(far))
        expectEqual(board.arrow(whole.id)?.props.end.binding?.address, PartAddress(other))
        expectEqual(board.arrow(whole.id)?[ChannelProperty.self], Asks.id)
        editor.selectedShapeIDs = [whole.id]
        for _ in 0..<4 where editor.focusedPart?.title != "End" { _ = h.key(Chord.optionBackTab) }
        _ = h.key(Chord.down)
        expectEqual(board.arrow(whole.id)?.props.end.binding?.address, PartAddress(other, part: farRows[0].id))
        _ = h.key(Chord.up)
        expectEqual(board.arrow(whole.id)?.props.end.binding?.address, PartAddress(other))
        // One that shows no rows is met whole, at its middle.
        let alone = try drag(to: CGPoint(x: 900, y: 615))
        expectEqual(alone.props.end.binding?.address, PartAddress(bare))
        expectEqual(alone[ChannelProperty.self], Asks.id)
        // By name the same: whole to whole, a row to a whole.
        let made = try require(editor.registry.drawConnection(from: board.docket, to: other, in: editor.shapeContext))
        expectEqual(made[ChannelProperty.self], Asks.id)
        expectEqual(made.typed(as: Arrow.self)?.props.end.binding?.address, PartAddress(other))
    },
])
