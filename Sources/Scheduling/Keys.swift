import Canvas
import CoreGraphics
import Selection

extension PluginID {
    public static let schedulingKeys: PluginID = "scheduling-keys"
}

/// The arrow keys on a shape in a slot: up and down move it a quarter hour (an hour with ⇧), left and right take it off the hours, and
/// ⌥ and ↑ or ↓, as its resize handles do, shorten or lengthen it.
public struct SchedulingKeysPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .schedulingKeys }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.arrowSteps { editor, ids, step in editor.scheduling?.arrow(step, on: ids) ?? [] }
    }
}

extension SchedulingService {
    /// The quarter hours a step of `length` points is: ten, ⇧'s, is an hour.
    private func minutes(_ length: CGFloat) -> Int { (abs(length) >= 10 ? 4 : 1) * Slot.step * (length < 0 ? -1 : 1) }

    /// The shapes of `ids` an arrow moved in time or off the hours, so Selection moves only the rest.
    func arrow(_ step: ArrowStep, on ids: [ShapeID]) -> Set<ShapeID> {
        let board = editor.board
        guard let hours = editor.hours(on: board) else { return [] }
        // One whose frame is moved with it goes as the frame does.
        let moving = Set(ids), kinds = editor.registry.containingKinds
        let slotted = ids.filter { id in
            guard editor.document[id]?[SlotProperty.self] != nil, !editor.isReadOnly(id) else { return false }
            return step.edge != nil || !editor.document.containers(of: id, containingKinds: kinds).contains(where: moving.contains)
        }
        guard !slotted.isEmpty else { return [] }
        if let edge = step.edge {
            if edge.y != 0, step.delta.y != 0 { resize(slotted, edge: edge.y, by: minutes(step.delta.y), in: hours) }
        } else if step.delta.x != 0 {
            unschedule(slotted, leftward: step.delta.x < 0, named: "Move")
        } else if step.delta.y != 0 {
            let by = minutes(step.delta.y)
            retime(slotted, "Move", in: hours) { slot in slot.moved(toStartAt: CGFloat(slot.start + by)) }
        }
        editor.revealIfOffscreen(slotted)
        return Set(slotted)
    }

    private func resize(_ ids: [ShapeID], edge: CGFloat, by minutes: Int, in hours: Hours) {
        retime(ids, "Resize", in: hours) { slot in
            edge > 0 ? Slot(start: slot.start, end: max(slot.end + minutes, slot.start + Slot.step))
                : Slot(start: min(slot.start + minutes, slot.end - Slot.step), end: slot.end)
        }
    }

    private func retime(_ ids: [ShapeID], _ name: String, in hours: Hours, _ change: (Slot) -> Slot) {
        let board = editor.board
        var times: [ShapeID: Slot] = [:]
        for id in ids { if let slot = editor.document[id]?[SlotProperty.self], change(slot) != slot { times[id] = change(slot) } }
        guard !times.isEmpty else { return }
        editor.transact(name) { transaction in
            for (id, slot) in times { transaction.update(id) { $0[SlotProperty.self] = slot } }
            transaction.placeScheduled(on: board, in: hours)
        }
        if let id = ids.first, let slot = times[id] { editor.announce(slot.times()) }
    }
}
