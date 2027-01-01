import Canvas
import CoreGraphics
import Draw

/// Draw's places, for a time: `canvas draw` puts a new shape with a `time-slot:` and no placement at that time, on a board with a day's
/// hours, beside what is there then. A plugin of its own beside `SchedulingPlugin`, which needs only the core.
public struct SchedulingDrawPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { "scheduling-draw" }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.drawPlaces(by: SlotProperty.key) { shapes, board, editor in
            guard let hours = editor.hours(on: board) else { return shapes.map { _ in nil } }
            var taken = Hours.taken(by: editor.contents(of: board).shapes)
            return shapes.map { shape in
                guard let slot = shape[SlotProperty.self] else { return nil }
                let frame = hours.frame(of: slot, beside: taken)
                taken.append(Hours.Taken(slot: slot, maxX: frame.maxX))
                return frame.origin
            }
        }
    }
}
