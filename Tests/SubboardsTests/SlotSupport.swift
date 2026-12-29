import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import Scheduling
import Subboards
import TableOfContents
import Titles

/// A thing on a board with words to say: its line in the table of contents, and on a card in a slot.
struct Slip: BoxShapeProps {
    static let kind: ShapeKind = "slip"
    static let properties = Properties<Slip> {
        Property("frame", \.frame).required()
        Property("words", \.words)
        Property("number", \.number)
        Property("isWrong", \.isWrong)
    }
    var frame: CGRect
    var words = ""
    var number: String?
    var isWrong = false
    init(_ words: String, number: String? = nil, isWrong: Bool = false, at place: Int = 0) {
        frame = CGRect(x: 0, y: CGFloat(place) * 80, width: 120, height: 60)
        (self.words, self.number, self.isWrong) = (words, number, isWrong)
    }
    init() { self.init("") }
}

private struct SlipDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Slip>, in context: RenderContext) {}
}

/// Slips, and the hours of one day on the root: 08:00 to 18:00 from x 100.
struct DayPlugin: CanvasPlugin {
    var id: PluginID { "day-test" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(SlipDefinition()) { slip in
            slip.label("Slip", systemImage: "doc")
            slip.contentsLine { slip, _ in
                ContentsLine(slip.props.words, placeholder: "Slip", symbol: slip.props.isWrong ? "xmark.circle.fill" : "eye",
                             color: slip.props.isWrong ? NSColor(srgbRed: 0.74, green: 0, blue: 0.08, alpha: 1) : nil, trailing: slip.props.number,
                             spoken: slip.props.isWrong && slip.props.number == nil ? "checks failed" : nil)
            }
        }
        registrar.hours { board, _ in board == .root ? Hours(origin: CGPoint(x: 100, y: 0), shown: 8...18) : nil }
    }
}

/// A subboard in a slot, or with none, and what's on its board, back to front.
struct Planned {
    var id = ShapeID()
    var title: String?
    var slot: String?
    var slips: [Slip] = []
    var x: CGFloat = 100
    var change: (inout ShapeRecord<Subboard>) -> Void = { _ in }

    var record: AnyShapeRecord {
        let slot = slot.flatMap { Slot($0) }, y = slot.map { HourScale.height(ofMinutes: $0.start) + HourScale.inset } ?? 0
        var sub = ShapeRecord(id: id, Subboard(frame: CGRect(origin: CGPoint(x: x, y: y), size: Subboard.defaultSize)))
        sub[TitleProperty.self] = title
        sub[SlotProperty.self] = slot
        change(&sub)
        return AnyShapeRecord(sub)
    }
}

/// The day with these on it, looked at at 100% from `top`, a time, 700 points of it.
@MainActor func dayHarness(_ planned: [Planned], from top: Double = 8, _ more: [any CanvasPlugin] = []) throws -> EditorHarness {
    let children = planned.filter { !$0.slips.isEmpty }.map { ($0.id, CanvasDocument(shapes: $0.slips.map { AnyShapeRecord(ShapeRecord($0)) })) }
    let h = try EditorHarness(plugins: subboardPlugins() + [DayPlugin()] + more,
                              file: CanvasFile(root: CanvasDocument(shapes: planned.map(\.record)), children: Dictionary(uniqueKeysWithValues: children)))
    h.editor.viewportDidResize(to: CGSize(width: 900, height: 700))
    h.editor.camera = Camera(origin: CGPoint(x: 0, y: HourScale.height(ofMinutes: Int(top * 60)) - 20), zoom: 1)
    return h
}
