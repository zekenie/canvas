import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import CoreGraphics
import TestKit
import Topology

// A kind that joins anything (`joinsAnything`): it has a gray dot on each side it names that no channel starts from, and a
// connection between one of its shapes and any other, either way round, is plain where the two share no channel. Where they share
// one, it's on that, as ever. Dockets (CanvasTesting), whose rows stand alone under a line of their own, stand in for APIs.

/// A channel on the dockets' rows alone, which any kind with dots may start, as the kit's calls is.
private enum Hail {}
extension Hail: Channel {
    static let id: ChannelID = "hail"
    static var color: NSColor { .systemGreen }
    static var isOnEveryChannel: Bool { false }
    static var anyKindMayStart: Bool { true }
}

/// A docket at (100, 100), 200 wide: its line 30 tall, three rows of 20 under it. Its own dots at its line's middle.
private let docketFrame = CGRect(x: 100, y: 100, width: 200, height: 90)
private let line = Docket.line(in: docketFrame)
private let lineMiddle = CGPoint(x: line.midX, y: line.midY), lineRight = CGPoint(x: line.maxX + 12, y: line.midY), lineLeft = CGPoint(x: line.minX - 12, y: line.midY)
private let docketTop = CGPoint(x: docketFrame.midX, y: docketFrame.minY - 12), docketBottom = CGPoint(x: docketFrame.midX, y: docketFrame.maxY + 12)
private func row(_ index: Int) -> CGRect { Docket.row(index, in: docketFrame) }

/// Dockets join anything, their rows on the hail, and they as wholes too with `whole`; boxes are on the wire; discs join nothing but by
/// their pipe.
@MainActor private struct Docks {
    let h: EditorHarness
    let connections = ConnectionLog()
    let docket: ShapeID
    let rows = ["one", "two", "three"].map { RosterRow(name: $0) }

    init(whole: Bool = false, more: [any CanvasPlugin] = []) throws {
        let hails = Contributor(id: "hails") { registrar in
            registrar.channel(Hail.self)
            registrar.partPorts(Docket.self, on: Hail.self)
            if whole { registrar.ports(Docket.self, on: Hail.self) }
            registrar.joinsAnything(Docket.self)
        }
        h = try portsHarness(connections, more: [DocketsPlugin(), hails] + more)
        docket = h.add(Docket(docketFrame, rows: rows))
    }

    /// Where a connection from `shape` on `channels` would end at `point` of another.
    func ending(from shape: ShapeID, part: PartID? = nil, on channels: [ChannelID], at far: ShapeID, _ point: CGPoint? = nil) throws -> ConnectionEnding? {
        let connection = Connection(shape: shape, side: .right, part: part, channels: channels, origin: .zero)
        return h.editor.ending(of: connection, at: try require(h.editor.document[far]), point: point)
    }
}

@MainActor let joinsAnythingTests = Suite("A kind that joins anything", [
    test("the report says so, and the registry: it has ports, on the sides it names, that start no channel") {
        let registry = try Docks().h.editor.registry
        expectEqual(reportLine(registry, "hails"), "channel hail · edge type hail · ports hail on rows → docket · ports joining anything → docket")
        expect(registry.joinsAnything(Docket.kind) && !registry.joinsAnything(Box.kind))
        expect(registry.hasPorts(Docket.kind))
        expectEqual(registry.dotChannels(of: Docket.kind), [], "not even the one any kind may start")
        expectEqual(registry.dotChannels(of: Box.kind), [Wire.id, Hail.id], "which a kind with dots of its own starts")
        expectEqual(registry.portSides(of: Docket.kind), [], "a plain connection takes any side, so none is named")
    },
    test("its dots are gray, left and right at the line it has of its own, and a drag from one begins a connection on no channel; over a row, the row's dots take their place") {
        let docks = try Docks(), h = docks.h
        let plain = render(h)
        h.move(to: lineMiddle)
        let hovered = render(h)
        for dot in [lineLeft, lineRight, docketTop, docketBottom] {
            expectEqual(dotPixels(plain, hovered, at: dot), 16, "\(dot)")
            let color = pixel(hovered, at: dot)
            expect((color.prefix(3).max() ?? 0) - (color.prefix(3).min() ?? 0) <= 6, "gray: \(color)")
        }
        h.move(to: CGPoint(x: row(1).midX, y: row(1).midY))
        let onRow = render(h)
        expectEqual(dotPixels(plain, onRow, at: lineRight), 0, "its own right one gives way to the row's")
        expectEqual(dotPixels(plain, onRow, at: CGPoint(x: row(1).maxX + 12, y: row(1).midY)), 16)
        expectEqual(dotPixels(plain, onRow, at: docketBottom), 16, "those above and below stay")
        h.connect(from: lineRight, to: CGPoint(x: 400, y: 300), via: lineMiddle)
        h.connect(from: CGPoint(x: row(1).maxX + 12, y: row(1).midY), to: CGPoint(x: 400, y: 300), via: CGPoint(x: row(1).midX, y: row(1).midY))
        expectEqual(docks.connections.begun.map(\.channels), [[], [Hail.id]])
        expectEqual(docks.connections.begun.map(\.part), [nil, docks.rows[1].id])
    },
    test("joined at its parts, a shape's dot is its last part's, and another's while the pointer is on that; a drag from it is from that part, and it stays with one drawn") {
        let atParts = Contributor(id: "docket-parts") { $0.joinsAnything(Docket.self, sides: [.right], atParts: true) }
        let connections = ConnectionLog(), h = try portsHarness(connections, more: [DocketsPlugin(), atParts])
        let rows = ["one", "two", "three"].map { RosterRow(name: $0) }
        h.add(Docket(docketFrame, rows: rows))
        func dot(_ index: Int) -> CGPoint { CGPoint(x: row(index).maxX + 12, y: row(index).midY) }
        let plain = render(h)
        h.move(to: lineMiddle)
        let hovered = render(h)
        expectEqual([dot(0), dot(1), dot(2), lineRight, docketBottom].map { dotPixels(plain, hovered, at: $0) }, [0, 0, 16, 0, 0])
        h.move(to: CGPoint(x: row(0).midX, y: row(0).midY))
        let onRow = render(h)
        expectEqual([dot(0), dot(1), dot(2)].map { dotPixels(plain, onRow, at: $0) }, [16, 0, 0])
        h.connect(from: dot(0), to: CGPoint(x: 400, y: 300), via: CGPoint(x: row(0).midX, y: row(0).midY))
        h.connect(from: dot(2), to: CGPoint(x: 400, y: 300), via: lineMiddle)
        expectEqual(connections.begun.map(\.part), [rows[0].id, rows[2].id])
        expectEqual(connections.begun.map(\.channels), [[], []])
    },
    test("a side a channel starts from keeps its dot: plain ones are added where there is none") {
        let wired = Contributor(id: "wired-dockets") { $0.ports(Docket.self, on: Wire.self, sides: [.left, .right]) }
        let registry = try Docks(more: [wired]).h.editor.registry
        expectEqual(registry.dotChannels(of: Docket.kind, side: .right), [Wire.id])
        expectEqual(registry.dotChannels(of: Docket.kind, side: .top), [])
        expectEqual(registry.portSides(of: Docket.kind), [.left, .right])
    },
    test("a connection to it or from it is plain with any shape it shares no channel with, and on the channel where they share one; two kinds that join nothing share one or nothing") {
        let docks = try Docks()
        let box = docks.h.add(Box(CGRect(x: 400, y: 100, width: 100, height: 100))), disc = docks.h.add(Disc(CGRect(x: 400, y: 300, width: 100, height: 100)))
        let tag = docks.h.add(Tag())
        let plain = ConnectionEnding(isAtPart: false, channel: nil)
        expectEqual(try docks.ending(from: docks.docket, on: [], at: box), plain)
        expectEqual(try docks.ending(from: docks.docket, on: [], at: disc), plain)
        expectEqual(try docks.ending(from: disc, on: [Pipe.id], at: docks.docket, lineMiddle), plain)
        expectEqual(try docks.ending(from: box, on: [Wire.id], at: disc), nil, "neither joins anything")
        expectEqual(try docks.ending(from: box, on: [Wire.id], at: box), ConnectionEnding(isAtPart: false, channel: Wire.id))
        expectEqual(try docks.ending(from: docks.docket, on: [], at: tag), nil, "never a connection")
        let editor = docks.h.editor
        expect(editor.joinsPlainly(try require(editor.document[box]), try require(editor.document[docks.docket])))
        expect(!editor.joinsPlainly(try require(editor.document[box]), try require(editor.document[disc])))
    },
    test("where it ends goes by the point: on the docket's line, the docket, plain; on a row, the row, on the channel the rows take, or plain at the row, which stands alone") {
        let docks = try Docks()
        let box = docks.h.add(Box(CGRect(x: 400, y: 100, width: 100, height: 100))), disc = docks.h.add(Disc(CGRect(x: 400, y: 300, width: 100, height: 100)))
        let onRow = CGPoint(x: row(2).midX, y: row(2).midY)
        expectEqual(try docks.ending(from: box, on: [Wire.id, Hail.id], at: docks.docket, lineMiddle), ConnectionEnding(isAtPart: false, channel: nil))
        expectEqual(try docks.ending(from: box, on: [Wire.id, Hail.id], at: docks.docket, onRow), ConnectionEnding(isAtPart: true, channel: Hail.id))
        expectEqual(try docks.ending(from: disc, on: [Pipe.id], at: docks.docket, onRow), ConnectionEnding(isAtPart: true, channel: nil))
        expectEqual(try docks.ending(from: box, on: [Wire.id, Hail.id], at: docks.docket), ConnectionEnding(isAtPart: true, channel: Hail.id), "with no point, whether it may")
        // Back on itself: from its own dot, the docket as a whole; from a row, another row by the channel, and nothing plain.
        expectEqual(try docks.ending(from: docks.docket, on: [], at: docks.docket, onRow), ConnectionEnding(isAtPart: false, channel: nil))
        expectEqual(try docks.ending(from: docks.docket, part: docks.rows[0].id, on: [Hail.id], at: docks.docket, onRow), ConnectionEnding(isAtPart: true, channel: Hail.id))
        expectEqual(try docks.ending(from: docks.docket, part: docks.rows[0].id, on: [], at: docks.docket, lineMiddle), nil)
    },
    test("while a plain connection is drawn, every shape it could end on is outlined, whatever its channels; a connection on a channel outlines the docket too") {
        let docks = try Docks(), h = docks.h
        h.add(Disc(discFrame))
        h.add(Box(aboveFrame))
        let plain = render(h)
        h.connect(from: lineRight, to: openSpace, via: lineMiddle, releasing: false)
        let drawing = render(h)
        expect(changedPixels(plain, drawing, in: discTop) > 20, "the disc")
        expect(changedPixels(plain, drawing, in: topEdge(of: aboveFrame)) > 100, "the box")
        h.release()
        h.connect(from: CGPoint(x: aboveFrame.midX, y: aboveFrame.maxY + 12), to: openSpace, via: CGPoint(x: aboveFrame.midX, y: aboveFrame.midY), releasing: false)
        let fromBox = render(h)
        expect(changedPixels(plain, fromBox, in: topEdge(of: docketFrame)) > 100, "the docket, from a box")
        expectEqual(changedPixels(plain, fromBox, in: discTop), 0, "not the disc, which joins nothing but by its pipe")
    },
    test("a stand-in for one joins anything too, and one for a kind that doesn't, doesn't") {
        let docks = try Docks(more: [relaysPlugin()]), h = docks.h
        let box = h.add(Box(aboveFrame)), disc = h.add(Disc(discFrame))
        let forDocket = h.add(Relay(CGRect(x: 600, y: 100, width: 100, height: 40), stands: [docks.docket]))
        let forBox = h.add(Relay(CGRect(x: 600, y: 200, width: 100, height: 40), stands: [box]))
        let forNothing = h.add(Relay(CGRect(x: 600, y: 300, width: 100, height: 40)))
        let plain = ConnectionEnding(isAtPart: false, channel: nil)
        expectEqual(try docks.ending(from: disc, on: [Pipe.id], at: forDocket), plain)
        expectEqual(try docks.ending(from: disc, on: [Pipe.id], at: forBox), nil)
        expectEqual(try docks.ending(from: docks.docket, on: [], at: forBox), plain, "the docket joins anything")
        expectEqual(try docks.ending(from: docks.docket, on: [], at: forNothing), nil, "but nothing that stands for nothing")
    },
    test("a channel on its rows and on the shape as a whole: the report and the registry say both, and one role for the two") {
        let registry = try Docks(whole: true).h.editor.registry
        expectEqual(reportLine(registry, "hails"), "channel hail · edge type hail · ports hail on rows → docket · ports hail → docket · ports joining anything → docket")
        expectEqual(registry.portChannels(of: Docket.kind), [Hail.id], "once")
        expectEqual(registry.partDotChannels(of: Docket.kind), [Hail.id])
        expectEqual(registry.dotChannels(of: Docket.kind), [Hail.id])
        expectEqual(registry.dotChannels(of: Docket.kind, side: .top), [Hail.id], "so no side is left a plain dot")
        expect(registry.takesOnParts(Docket.kind, Hail.id, as: .target) && registry.takes(Docket.kind, Hail.id, as: .target, side: .left))
        expect(registry.hasPorts(Docket.kind, onParts: true) && registry.hasPorts(Docket.kind, onParts: false))
        expectEqual(registry.connectionChannel(from: Docket.kind, to: Docket.kind), Hail.id)
        let swapped = try portsHarness(more: [DocketsPlugin(), Contributor(id: "hails") {
            $0.channel(Hail.self)
            $0.ports(Docket.self, on: Hail.self, sides: [.left])
            $0.partPorts(Docket.self, on: Hail.self)
        }]).editor.registry
        expectEqual(swapped.portSides(of: Docket.kind, on: Hail.id, as: .target), [.left], "whichever is said first")
        expectEqual(swapped.partDotChannels(of: Docket.kind), [Hail.id])
        expectThrows(RegistryError.invalid(point: "ShapePorts", reason: "hails gives docket ports on channel hail in one role on its rows and another as a whole")) {
            _ = try portsHarness(more: [DocketsPlugin(), Contributor(id: "hails") {
                $0.channel(Hail.self)
                $0.partPorts(Docket.self, on: Hail.self)
                $0.ports(Docket.self, on: Hail.self, role: .source)
            }])
        }
    },
    test("its dots are on the channel left and right at the line it has of its own, and above and below; over a row, the row's take those at its sides") {
        let docks = try Docks(whole: true), h = docks.h
        let plain = render(h)
        h.move(to: lineMiddle)
        let hovered = render(h)
        for dot in [lineLeft, lineRight, docketTop, docketBottom] {
            expectEqual(dotPixels(plain, hovered, at: dot), 16, "\(dot)")
            let color = pixel(hovered, at: dot)
            expect(color[1] > color[0] + 40, "the hail's green: \(color)")
        }
        h.move(to: CGPoint(x: row(1).midX, y: row(1).midY))
        let onRow = render(h)
        expectEqual(dotPixels(plain, onRow, at: lineRight), 0)
        expectEqual(dotPixels(plain, onRow, at: CGPoint(x: row(1).maxX + 12, y: row(1).midY)), 16)
        h.connect(from: lineRight, to: CGPoint(x: 400, y: 300), via: lineMiddle)
        expectEqual(docks.connections.begun.map(\.channels), [[Hail.id]])
        expectEqual(docks.connections.begun.map(\.part), [nil])
    },
    test("where it ends goes by the point: on its line, or where it shows no row, the docket on the channel; on a row, the row; back on itself, two rows or the whole") {
        let docks = try Docks(whole: true), h = docks.h
        let box = h.add(Box(CGRect(x: 400, y: 100, width: 100, height: 100)))
        let bare = h.add(Docket(CGRect(x: 100, y: 400, width: 200, height: 30), rows: []))
        let onRow = CGPoint(x: row(2).midX, y: row(2).midY)
        let whole = ConnectionEnding(isAtPart: false, channel: Hail.id), atRow = ConnectionEnding(isAtPart: true, channel: Hail.id)
        expectEqual(try docks.ending(from: box, on: [Wire.id, Hail.id], at: docks.docket, lineMiddle), whole)
        expectEqual(try docks.ending(from: box, on: [Wire.id, Hail.id], at: docks.docket, onRow), atRow)
        expectEqual(try docks.ending(from: docks.docket, part: docks.rows[0].id, on: [Hail.id], at: bare, CGPoint(x: 200, y: 410)), whole, "none to be at")
        // Its own dot back on it is the docket to itself, wherever on it; a row's, another row and never its own docket.
        expectEqual(try docks.ending(from: docks.docket, on: [Hail.id], at: docks.docket, onRow), whole)
        expectEqual(try docks.ending(from: docks.docket, part: docks.rows[0].id, on: [Hail.id], at: docks.docket, onRow), atRow)
        expectEqual(try docks.ending(from: docks.docket, part: docks.rows[0].id, on: [Hail.id], at: docks.docket, lineMiddle), atRow)
        // What a connection drawn already goes by, as an end of it is moved.
        let record = try require(h.editor.document[docks.docket]), shapes = h.editor.shapeContext
        expect(!shapes.channelEndIsAtPart(of: record, on: Hail.id, as: .target, at: lineMiddle))
        expect(shapes.channelEndIsAtPart(of: record, on: Hail.id, as: .target, at: onRow))
        expect(!shapes.channelEndIsAtPart(of: record, on: Hail.id, as: .target, at: nil), "put there by keys, the docket")
        let rowsOnly = try Docks()
        expect(rowsOnly.h.editor.shapeContext.channelEndIsAtPart(of: try require(rowsOnly.h.editor.document[rowsOnly.docket]), on: Hail.id, as: .target, at: lineMiddle),
               "a docket whose rows alone take it")
    },
    test("a stand-in for one takes it as a whole, on its own sides, and a row of one by name; a stand-in for one of each takes what both do") {
        let discs = Contributor(id: "hailed-discs") { $0.ports(Disc.self, on: Hail.self) }
        let docks = try Docks(whole: true, more: [relaysPlugin(), discs]), h = docks.h
        let box = h.add(Box(aboveFrame))
        let relay = h.add(Relay(CGRect(x: 600, y: 100, width: 100, height: 40), stands: [docks.docket]))
        expectEqual(try docks.ending(from: box, on: [Wire.id, Hail.id], at: relay, CGPoint(x: 650, y: 110)), ConnectionEnding(isAtPart: false, channel: Hail.id), "a drop on the pill is the docket")
        let registry = h.editor.registry
        expectEqual(registry.dotChannels(of: Relay.kind, standingFor: [Docket.kind]), [Hail.id])
        expect(registry.takesOnParts(Relay.kind, standingFor: [Docket.kind], Hail.id, as: .target), "a row of it, named")
        expectEqual(registry.dotChannels(of: Relay.kind, standingFor: [Docket.kind, Disc.kind]), [Hail.id], "a docket and a disc: as wholes")
        expect(!registry.takesOnParts(Relay.kind, standingFor: [Docket.kind, Disc.kind], Hail.id, as: .target), "a disc has no rows")
        let rowsOnly = try Docks(more: [relaysPlugin(), discs])
        expect(!rowsOnly.h.editor.registry.takes(Relay.kind, standingFor: [Docket.kind, Disc.kind], Hail.id, as: .target), "the one's rows and the other's whole share nothing")
        let its = rowsOnly.h.add(Relay(CGRect(x: 600, y: 100, width: 100, height: 40), stands: [rowsOnly.docket]))
        expectEqual(try rowsOnly.ending(from: rowsOnly.docket, part: rowsOnly.rows[0].id, on: [Hail.id], at: its)?.channel, nil, "never at no row")
    },
])
