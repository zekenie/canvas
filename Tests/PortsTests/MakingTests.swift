import Adornments
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import ContextMenus
import CoreGraphics
import Draw
import Geometry
import Keyboard
import Selection
import Mentions
import SlashCommands
import TableOfContents
import TestKit
import Titles
import Topology

// A drag from a port let go on nothing, where there is one thing to make and it says so (`ConnectMaking.isMadeAtOnce`):
// made there and joined, with no list.

/// A box that says a connection from it may go on to a new disc.
private struct Spout: BoxShapeProps {
    static let kind: ShapeKind = "spout"
    static let properties = Properties<Spout> { Property("frame", \.frame).required() }
    var frame = CGRect.zero
}

private struct SpoutDefinition {}

extension SpoutDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Spout>, in context: RenderContext) {}
}

@MainActor private func spouts(atOnce: Bool, makings count: Int = 1) -> Contributor {
    Contributor(id: "spouts") { registrar in
        registrar.shape(SpoutDefinition()) { spout in
            let another = spout.placement(size: CGSize(width: 40, height: 40)) { Spout() }
            spout.connectMakings { _, _, _ in
                (0..<count).map { ConnectMaking(title: "New disc \($0)", step: "New Disc", made: .shape(another, at: nil), isMadeAtOnce: atOnce) }
            }
        }
        registrar.ports(Spout.self, on: Wire.self)
    }
}

@MainActor private func letGo(atOnce: Bool, makings: Int = 1) throws -> (EditorHarness, ShapeID) {
    let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), TopologyPlugin(), FixturesPlugin(), LinksPlugin(), PortsPlugin(),
                                        channelsPlugin(), linkConnectorPlugin(), DrawPlugin(), PortEdgesPlugin(), AdornmentsPlugin(), SlashCommandsPlugin(),
                                        TableOfContentsPlugin(), TitlesPlugin(), ContextMenusPlugin(), MentionsPlugin(), ConnectPickerPlugin(),
                                        spouts(atOnce: atOnce, makings: makings)])
    h.editor.viewportDidResize(to: CGSize(width: 800, height: 600))
    let spout = h.add(Spout(frame: boxFrame))
    let connection = Connection(shape: spout, side: .right, channels: [Wire.id], origin: rightDot)
    h.editor.connectionLetGo(connection, drawn: AnyShapeRecord(ShapeRecord(Link())), at: CGPoint(x: 450, y: 150))
    return (h, spout)
}

@MainActor let connectMakingTests = Suite("Making at a port's drag", [
    test("the one making that says so is made where the drag let go, joined, in a step of its name, with no list") {
        let (h, _) = try letGo(atOnce: true)
        expect(h.editor.connectPicker?.isOpen == false)
        expectEqual(h.editor.document.shapes.filter { $0.kind == Spout.kind }.count, 2)
        expectEqual(h.editor.document.shapes.filter { $0.kind == Link.kind }.count, 1, "and the arrow to it")
        expectEqual(h.editor.undoHistory.undoName, "New Disc")
        h.editor.undo()
        expectEqual(h.editor.document.shapes.map(\.kind), [Spout.kind], "one step")
    },
    test("without that, or with more than one thing to make, the list opens") {
        let (h, _) = try letGo(atOnce: false)
        expect(h.editor.connectPicker?.isOpen == true && h.editor.document.shapes.count == 1)
        let (two, _) = try letGo(atOnce: true, makings: 2)
        expect(two.editor.connectPicker?.isOpen == true && two.editor.document.shapes.count == 1)
    },
])
