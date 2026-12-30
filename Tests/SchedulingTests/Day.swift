import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import DetailPanel
import Geometry
import Keyboard
import Scheduling
import Selection
import SlashCommands
import TestKit

/// A made-up shape that can be planned: a box of its own size without a time.
struct Chip: BoxShapeProps {
    static let kind: ShapeKind = "chip"
    static let properties = Properties<Chip> {
        Property("frame", \.frame).required()
    }
    static let size = CGSize(width: 200, height: 100)
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
    init() { self.init(.zero) }
}

@MainActor private struct ChipDefinition {}

extension ChipDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Chip>, in context: RenderContext) {
        context.fillWithShadow(CGPath(rect: context.shapes.frame(of: shape), transform: nil), .systemGray)
    }
}

extension ChipDefinition: SlotSized {
    func unscheduledSize(of shape: ShapeRecord<Chip>, in context: ShapeContext) -> CGSize { Chip.size }
}

/// A box that owns a board with no hours.
struct Drawer: BoxShapeProps {
    static let kind: ShapeKind = "drawer"
    static let properties = Properties<Drawer> {
        Property("frame", \.frame).required()
    }
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
    init() { self.init(.zero) }
}

@MainActor private struct DrawerDefinition {}
extension DrawerDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Drawer>, in context: RenderContext) {}
}
extension DrawerDefinition: BoardOwning {}

/// A box that owns a board and can be planned; its own size is whatever its box is.
struct Crate: BoxShapeProps {
    static let kind: ShapeKind = "crate"
    static let properties = Properties<Crate> {
        Property("frame", \.frame).required()
    }
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
    init() { self.init(.zero) }
}

@MainActor private struct CrateDefinition {}
extension CrateDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Crate>, in context: RenderContext) {}
}
extension CrateDefinition: BoardOwning {}
extension CrateDefinition: SlotSized {
    func unscheduledSize(of shape: ShapeRecord<Crate>, in context: ShapeContext) -> CGSize { shape.props.frame.size }
}

/// The hours of the test's one day, on the root: 08:00 to 18:00 from x 100, a meeting from 10 to 11.
@MainActor let testHours = Hours(origin: CGPoint(x: 100, y: 0), shown: 8...18, taken: [.init(slot: Slot("10:00-11:00")!, maxX: 440)])

private struct DayPlugin: CanvasPlugin {
    /// Whether a crate is what a block is.
    let blocks: Bool
    var id: PluginID { "day-test" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(ChipDefinition()) { chip in
            chip.schedulable()
            chip.tool(label: "Chip", systemImage: "square", shortcut: "j", placing: chip.placement(size: Chip.size) { Chip() })
        }
        registrar.shape(DrawerDefinition())
        registrar.shape(CrateDefinition()) { crate in
            crate.label("Crate", systemImage: "shippingbox")
            crate.schedulable()
            if blocks { crate.madeOnHours(crate.placement(size: Desk.crateSize) { Crate() }) }
        }
        registrar.hours { board, _ in board == .root ? testHours : nil }
        registrar.readOnlyShapes { $0.typed(as: Chip.self)?.props.frame.width == 123 }
    }
}

/// The board, with chips off the hours to drag onto them. View points are world points: the camera stays where it starts.
@MainActor
struct Desk {
    let h: EditorHarness

    static let crateSize = CGSize(width: 200, height: 160)

    init(_ more: [any CanvasPlugin] = [], blocks: Bool = false) throws {
        h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), SlashCommandsPlugin(), DetailPanelPlugin(), SchedulingPlugin(),
                                        SchedulingKeysPlugin(), SchedulingCommandsPlugin(), SchedulingDetailsPlugin(), DayPlugin(blocks: blocks)]
            + (blocks ? [SchedulingBlocksPlugin()] : []) + more)
    }

    var editor: CanvasEditor { h.editor }

    /// A chip well off the hours.
    func chip(at origin: CGPoint = CGPoint(x: 600, y: 700)) -> ShapeID { editor.add(Chip(CGRect(origin: origin, size: Chip.size))) }

    /// A drag of `ids` by the first, until its top left corner is at `origin`; let go. It's held at its middle across and `down` from its
    /// top: by default just under the top of one with no time, whose time the pointer says, and lower on one with a time, clear of the
    /// handle there.
    func drag(_ ids: [ShapeID], to origin: CGPoint, down: CGFloat? = nil, release: Bool = true) {
        editor.selectedShapeIDs = []
        let frame = self.frame(ids[0])
        editor.selectedShapeIDs = ids
        let grab = CGPoint(x: frame.midX, y: frame.minY + (down ?? (slot(ids[0]) == nil ? 2 : min(frame.height / 2, 30))))
        h.press(at: grab)
        h.drag(to: grab + (origin - frame.origin) * 0.5)
        h.drag(to: grab + (origin - frame.origin))
        if release { h.release() }
    }

    /// The chip tool, picked and clicked at `point`; the shape it put down.
    func click(_ point: CGPoint) -> ShapeID {
        let before = Set(editor.document.shapes.map(\.id))
        _ = h.key("j")
        h.click(at: point)
        return editor.document.shapes.first(where: { !before.contains($0.id) })!.id
    }

    /// Where a shape is drawn.
    func frame(_ id: ShapeID) -> CGRect { editor.shapeContext.frame(of: id)! }
    func slot(_ id: ShapeID) -> String? { editor.document[id]?[SlotProperty.self]?.text }
    func origin(_ id: ShapeID) -> CGPoint? { editor.document[id]?.box?.origin }

    /// A chip already on the hours at `time`.
    func scheduled(_ time: String) -> ShapeID {
        let id = chip()
        editor.selection = id
        editor.scheduling(run: "schedule", time, on: [id])
        return id
    }
}

extension CanvasEditor {
    /// Runs a command of the bar on these shapes, as typing it there does.
    @discardableResult
    func scheduling(run name: String, _ argument: String = "", on ids: [ShapeID]) -> Bool {
        slashCommands!.run(name, for: .selection(ids), with: SlashArguments(argument))
    }
}

/// The top of a time on the hours: y 0 is midnight, an hour 78.
@MainActor func top(_ hour: Double) -> CGFloat { CGFloat(hour) * 78 + 1 }
