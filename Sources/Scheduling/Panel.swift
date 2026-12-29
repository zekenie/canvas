import Canvas
import DetailPanel

extension PluginID {
    public static let schedulingDetails: PluginID = "scheduling-details"
}

/// A scheduled shape's times in its panel, with what takes them away.
public struct SchedulingDetailsPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .schedulingDetails }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.forShapes(holding: SlotProperty.self) { schedulable in
            schedulable.detailStatus { record, context in
                guard let slot = record[SlotProperty.self], let scheduling = context.service(SchedulingService.self) else { return [] }
                let id = record.id
                return [DetailStatus(slot.times(), actions: [DetailStatusAction("Unschedule") { [weak scheduling] in scheduling?.unschedule([id]) }])]
            }
        }
    }
}
