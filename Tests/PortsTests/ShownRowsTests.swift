import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import CoreGraphics
import Geometry
import TestKit
import Topology

// A stand-in that draws the rows of what it stands for (a reference expanded) is let go on as that shape is: at the row under the
// point, on the channel the row takes, or plain at a row that stands alone. Closed, as a pill, it has no row to let go on. A bay is
// such a stand-in here, over dockets (rows that stand alone under a line of the docket's own, as an API's) and rosters (rows read
// with their shape, as a table's).

/// A channel on rows alone, which any kind with dots may start, as the kit's calls is on an API's endpoints.
private enum Hail {}
extension Hail: Channel {
    static let id: ChannelID = "hail"
    static var isOnEveryChannel: Bool { false }
    static var anyKindMayStart: Bool { true }
}

/// A box that stands for the shapes it cites, and, open, draws the first's rows under a name of its own.
private struct Bay: BoxShapeProps {
    static let kind: ShapeKind = "bay"
    static let properties = Properties<Bay> {
        Property("frame", \.frame).required()
        Property("stands", \.stands)
        Property("isOpen", \.isOpen)
    }
    /// How tall its name is, over what it draws.
    static let name: CGFloat = 40
    var frame: CGRect
    var stands: [Citation]
    var isOpen: Bool

    init(_ frame: CGRect, stands: [ShapeID] = [], isOpen: Bool = true) {
        self.frame = frame
        self.stands = stands.map(Citation.init)
        self.isOpen = isOpen
    }

    init() { self.init(.zero) }
}

private struct BayDefinition {}

extension BayDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Bay>, in context: RenderContext) {}

    /// Open, its rows are those of what it stands for, as wide as it is and as far under its name as they are under their shape's top.
    func geometry(of shape: ShapeRecord<Bay>, in context: ShapeContext) -> ShapeGeometry {
        let frame = shape.frame
        guard shape.props.isOpen, let shown = shape.props.stands.first.flatMap({ context.geometry(of: $0.shape) }) else {
            return ShapeGeometry(outline: frame.polygon, bounds: frame)
        }
        func drawn(_ rect: CGRect) -> CGRect {
            CGRect(x: frame.minX, y: frame.minY + Bay.name + rect.minY - shown.bounds.minY, width: frame.width, height: rect.height)
        }
        let parts = shown.parts.frames.map { PartFrame(id: $0.id, rect: drawn($0.rect), isShown: $0.isShown, isConnectable: $0.isConnectable) }
        return ShapeGeometry(outline: frame.polygon, bounds: frame, parts: PartFrames(parts), line: shown.line.map(drawn))
    }
}

/// A docket and a roster, each with a bay for it, and a box and a disc to connect from.
@MainActor private struct Bays {
    let h: EditorHarness
    let rows = ["one", "two", "three"].map { RosterRow(name: $0) }
    let docket: ShapeID, roster: ShapeID, box: ShapeID, disc: ShapeID
    let forDocket: ShapeID, forRoster: ShapeID

    /// `whole`: dockets take the hail as a whole as well as on their rows, as a class takes calls.
    init(isOpen: Bool = true, whole: Bool = false) throws {
        let channels = Contributor(id: "bays") { registrar in
            registrar.channel(Hail.self)
            registrar.channel(Tether.self)
            registrar.partPorts(Docket.self, on: Hail.self)
            if whole { registrar.ports(Docket.self, on: Hail.self) }
            registrar.joinsAnything(Docket.self)
            registrar.partPorts(Roster.self, on: Tether.self)
            registrar.shape(BayDefinition()) { bay in
                bay.portsOnEveryChannel(sides: [.left, .right])
                bay.standsIn { shape, _ in shape.props.stands.isEmpty ? nil : .shapes(shape.props.stands.map(\.shape)) }
            }
        }
        h = try portsHarness(more: [RostersPlugin(), DocketsPlugin(), channels])
        docket = h.add(Docket(CGRect(x: 0, y: 1000, width: 200, height: 90), rows: rows))
        roster = h.add(Roster(CGRect(x: 400, y: 1000, width: 200, height: 70), rows: rows))
        box = h.add(Box(CGRect(x: 0, y: 1400, width: 100, height: 100)))
        disc = h.add(Disc(CGRect(x: 400, y: 1400, width: 100, height: 100)))
        forDocket = h.add(Bay(CGRect(x: 100, y: 100, width: 220, height: 140), stands: [docket], isOpen: isOpen))
        forRoster = h.add(Bay(CGRect(x: 500, y: 100, width: 220, height: 120), stands: [roster], isOpen: isOpen))
    }

    func record(_ id: ShapeID) throws -> AnyShapeRecord { try require(h.editor.document[id]) }

    /// Points of a bay: on its name, on the line the docket it draws has of its own, and on row `index`.
    let onName = CGPoint(x: 210, y: 110)
    let onLine = CGPoint(x: 210, y: 100 + Bay.name + Docket.head / 2)
    func onRow(_ index: Int) -> CGPoint { CGPoint(x: 210, y: 100 + Bay.name + Docket.head + (CGFloat(index) + 0.5) * Roster.rowHeight) }
    func onRosterRow(_ index: Int) -> CGPoint { CGPoint(x: 610, y: 100 + Bay.name + Roster.head + (CGFloat(index) + 0.5) * Roster.rowHeight) }

    func ending(from shape: ShapeID, part: PartID? = nil, on channels: [ChannelID], at far: ShapeID, _ point: CGPoint?) throws -> ConnectionEnding? {
        h.editor.ending(of: Connection(shape: shape, side: .right, part: part, channels: channels, origin: .zero), at: try record(far), point: point)
    }
}

private let plain = ConnectionEnding(isAtPart: false, channel: nil), plainAtRow = ConnectionEnding(isAtPart: true, channel: nil)
private let hailed = ConnectionEnding(isAtPart: false, channel: Hail.id), hailedAtRow = ConnectionEnding(isAtPart: true, channel: Hail.id)
private let tetheredAtRow = ConnectionEnding(isAtPart: true, channel: Tether.id)

@MainActor let shownRowsTests = Suite("Ports on the rows a stand-in shows", [
    test("open, a connection ends at the row under it on what the row takes, as on the shape itself; on its name or that shape's own line, at it as a whole") {
        let bays = try Bays(), at = bays.forDocket
        let hails = [Wire.id, Hail.id]
        for index in 0..<3 { expectEqual(try bays.ending(from: bays.box, on: hails, at: at, bays.onRow(index)), hailedAtRow, "row \(index)") }
        expectEqual(try bays.ending(from: bays.box, on: hails, at: at, nil), hailedAtRow, "with no point, whether it may")
        expectEqual(try bays.ending(from: bays.box, on: hails, at: at, bays.onLine), plain)
        expectEqual(try bays.ending(from: bays.box, on: hails, at: at, bays.onName), plain)
        // What the shape itself says, point for point.
        let docket = try bays.record(bays.docket), line = Docket.line(in: CGRect(x: 0, y: 1000, width: 200, height: 90))
        expectEqual(try bays.ending(from: bays.box, on: hails, at: docket.id, CGPoint(x: 100, y: line.midY)), plain)
        expectEqual(try bays.ending(from: bays.box, on: hails, at: docket.id, CGPoint(x: 100, y: line.maxY + 30)), hailedAtRow)
    },
    test("closed, it has no row to let go on: what its shape takes on its rows alone isn't taken, at any point of it") {
        let bays = try Bays(isOpen: false)
        for point in [bays.onName, bays.onRow(1), nil] {
            expectEqual(try bays.ending(from: bays.box, on: [Wire.id, Hail.id], at: bays.forDocket, point), plain, "\(String(describing: point))")
        }
        expectEqual(try bays.ending(from: bays.roster, part: bays.rows[0].id, on: [Tether.id], at: bays.forRoster, bays.onRosterRow(1)), nil, "a key ends at no row")
    },
    test("a plain connection ends at the row under it where the row stands alone in its own shape, and at the whole where it is read with it") {
        let bays = try Bays()
        expectEqual(try bays.ending(from: bays.disc, on: [Pipe.id], at: bays.forDocket, bays.onRow(2)), plainAtRow)
        expectEqual(try bays.ending(from: bays.disc, on: [Pipe.id], at: bays.forDocket, bays.onName), plain)
        expectEqual(try bays.ending(from: bays.docket, on: [], at: bays.forRoster, bays.onRosterRow(1)), plain, "a roster's row is read with it")
    },
    test("a key ends at a row a stand-in draws, at the nearest where it's let go on none; and one row of it joins another") {
        let bays = try Bays()
        expectEqual(try bays.ending(from: bays.roster, part: bays.rows[0].id, on: [Tether.id], at: bays.forRoster, bays.onRosterRow(2)), tetheredAtRow)
        expectEqual(try bays.ending(from: bays.roster, part: bays.rows[0].id, on: [Tether.id], at: bays.forRoster, CGPoint(x: 610, y: 110)), tetheredAtRow)
        expectEqual(try bays.ending(from: bays.forDocket, part: bays.rows[0].id, on: [Hail.id], at: bays.forDocket, bays.onRow(1)), hailedAtRow)
        expectEqual(try bays.ending(from: bays.forRoster, part: bays.rows[0].id, on: [Tether.id], at: bays.forRoster, bays.onRosterRow(1)), tetheredAtRow)
    },
    test("a channel taken on the rows and as a whole goes by the point, open; closed, it is the whole anywhere") {
        let open = try Bays(whole: true), closed = try Bays(isOpen: false, whole: true), hails = [Wire.id, Hail.id]
        expectEqual(try open.ending(from: open.box, on: hails, at: open.forDocket, open.onRow(1)), hailedAtRow)
        expectEqual(try open.ending(from: open.box, on: hails, at: open.forDocket, open.onLine), hailed)
        expectEqual(try open.ending(from: open.box, on: hails, at: open.forDocket, open.onName), hailed)
        expectEqual(try closed.ending(from: closed.box, on: hails, at: closed.forDocket, closed.onRow(1)), hailed)
    },
    test("an end already drawn is judged the same as it's moved: taken open, at the row under it; not taken closed") {
        for isOpen in [true, false] {
            let bays = try Bays(isOpen: isOpen), shapes = bays.h.editor.shapeContext
            for (channel, bay, point) in [(Hail.id, bays.forDocket, bays.onRow(1)), (Tether.id, bays.forRoster, bays.onRosterRow(1))] {
                var tag = ShapeRecord(Tag())
                tag[ChannelProperty.self] = channel
                let record = try bays.record(bay)
                expectEqual(bays.h.editor.portsAllow(AnyShapeRecord(tag), as: .target, at: record), isOpen, "\(channel)")
                expectEqual(shapes.channelEndIsAtPart(of: record, on: channel, as: .target, at: point), isOpen, "\(channel)")
                expectEqual(shapes.channelEndIsAtPart(of: record, on: channel, as: .target, at: nil), isOpen, "\(channel), put there by keys")
            }
            expectEqual(shapes.plainEndIsAtPart(of: try bays.record(bays.forDocket), at: bays.onRow(1)), isOpen)
            expect(!shapes.plainEndIsAtPart(of: try bays.record(bays.forRoster), at: bays.onRosterRow(1)))
        }
    },
    test("it follows its look as it opens and closes, though what it stands for is the same") {
        let bays = try Bays(isOpen: false)
        @MainActor func ends() throws -> ConnectionEnding? { try bays.ending(from: bays.box, on: [Hail.id], at: bays.forDocket, bays.onRow(0)) }
        expectEqual(try ends(), plain)
        for isOpen in [true, false, true] {
            bays.h.editor.transact { $0.update(bays.forDocket, as: Bay.self) { $0.props.isOpen = isOpen } }
            expectEqual(try ends(), isOpen ? hailedAtRow : plain)
        }
    },
    test("a row that heads others is no end there either, and one standing for nothing takes nothing") {
        let bays = try Bays(), headed = [RosterRow(name: "group:"), RosterRow(name: "one")]
        bays.h.editor.transact { $0.update(bays.docket, as: Docket.self) { $0.props.rows = headed } }
        expectEqual(bays.h.editor.shapeContext.row(atNearest: bays.onRow(0), of: try bays.record(bays.forDocket)), headed[1].id, "the row under it")
        bays.h.editor.transact { $0.update(bays.forDocket, as: Bay.self) { $0.props.stands = [] } }
        expectEqual(try bays.ending(from: bays.box, on: [Hail.id], at: bays.forDocket, bays.onRow(0)), nil)
    },
])

extension ShapeContext {
    /// The row an end let go at `point` of `shape` binds: the nearest that is one.
    fileprivate func row(atNearest point: CGPoint, of shape: AnyShapeRecord) -> PartID? { geometry(of: shape.id)?.parts.frame(nearestY: point.y)?.id }
}
