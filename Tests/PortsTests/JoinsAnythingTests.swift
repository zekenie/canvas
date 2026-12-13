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

/// Dockets join anything, their rows on the hail; boxes are on the wire; discs join nothing but by their pipe.
@MainActor private struct Docks {
    let h: EditorHarness
    let connections = ConnectionLog()
    let docket: ShapeID
    let rows = ["one", "two", "three"].map { RosterRow(name: $0) }

    init(more: [any CanvasPlugin] = []) throws {
        let hails = Contributor(id: "hails") { registrar in
            registrar.channel(Hail.self)
            registrar.partPorts(Docket.self, on: Hail.self)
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
])
