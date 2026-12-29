import Canvas
import CoreGraphics
import Selection

extension PluginID {
    public static let scheduling: PluginID = "scheduling"
}

/// Scheduling: a shape planned for a time of a day. A kind opts in (`schedulable()`), a plugin that draws a day says where its hours are
/// (`registrar.hours`), and a shape put on them takes the slot it's put at, a quarter hour at a time; dragged off them, it has none.
public struct SchedulingPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .scheduling }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.declare(SlotProperty.self)
        registrar.service { SchedulingService(editor: $0) }
        // One a tool puts down on the hours has its time before its name is typed, and lies in the lane as it is.
        registrar.placementFit { fit in fit.context.service(SchedulingService.self)?.fit(fit) }
        registrar.overlay(SlotPreview())
    }
}

extension ShapeRegistrar where Definition: SlotSized {
    /// Shapes of this kind can be given a time of the day whose hours they're put on (`SlotProperty`): as long as their slot while they
    /// have one, resized by the quarter hour.
    public mutating func schedulable() {
        optIn(to: SlotProperty.self)
        resizable(minimumSize: CGSize(width: HourScale.lane, height: HourScale.height(ofMinutes: Slot.step) - 2 * HourScale.inset))
    }
}
