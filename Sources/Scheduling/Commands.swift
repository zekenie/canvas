import Canvas
import SlashCommands

extension PluginID {
    public static let schedulingCommands: PluginID = "scheduling-commands"
}

/// `/schedule 14:30` (or `14:30-15:30`) and `/unschedule` in the command bar, on a board with a day's hours, for what can be scheduled; and
/// `/schedule` for anything else with a box, which goes in a block at that time.
public struct SchedulingCommandsPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .schedulingCommands }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.selectionSlashCommand(.atOnce("schedule", argument: "14:30", when: { target, editor in
            SchedulingService.picked(target, editor) { _ in true } || SchedulingService.pickedForBlock(target, editor)
        }, accepts: { Slot.typed($0.text) != nil }, run: { target, arguments, editor in
            editor.scheduling?.schedule(target.shapes, at: arguments.text)
        }).otherWords("time", "slot"))
        registrar.selectionSlashCommand(.atOnce("unschedule", when: { target, editor in
            SchedulingService.picked(target, editor) { $0[SlotProperty.self] != nil }
        }, run: { target, _, editor in
            editor.scheduling?.unschedule(target.shapes)
        }))
    }
}

extension SchedulingService {
    /// Whether shapes picked out, on a board with hours, hold one that can be scheduled and is `wanted`.
    static func picked(_ target: SlashTarget, _ editor: CanvasEditor, where wanted: (AnyShapeRecord) -> Bool) -> Bool {
        guard case .selection(let ids) = target, editor.hours(on: editor.board) != nil, let scheduling = editor.scheduling else { return false }
        return ids.contains { id in editor.document[id].map { scheduling.isSchedulable($0.kind) && wanted($0) } ?? false }
    }

    /// Whether shapes picked out, on a board with hours, would go in a block.
    static func pickedForBlock(_ target: SlashTarget, _ editor: CanvasEditor) -> Bool {
        guard case .selection(let ids) = target, editor.hours(on: editor.board) != nil, let scheduling = editor.scheduling else { return false }
        return scheduling.makesBlocks && scheduling.isForBlock(ids) && !ids.contains { editor.isReadOnly($0) }
    }
}
