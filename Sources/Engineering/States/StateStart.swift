import Canvas
import ContextMenus
import SlashCommands

// Where a machine starts, said by the person: Start State, a checked item in the menu of states (the Shape menu's too), and
// `/start-state`, or `/clear-start-state` where they all are. A machine may have several, or none said.

extension CanvasEditor {
    /// Makes each state of `ids` on the board shown a start, or, where they all are, none of them one, in one step, "Make Start State" or
    /// "Clear Start State". A read-only one stays as it is, and shakes. Whether any changed.
    @discardableResult
    public func toggleStart(_ ids: [ShapeID]) -> Bool {
        let states = ids.compactMap { document[$0]?.typed(as: MachineState.self) }
        let start = !states.allSatisfy(\.props.start), step = start ? StateStyle.makeStartStep : StateStyle.clearStartStep
        guard !states.isEmpty else { return false }
        transact(step) { transaction in
            for state in states where state.props.start != start { transaction.update(state.id, as: MachineState.self) { $0.props.start = start } }
        }
        guard states.contains(where: { document[$0.id]?.typed(as: MachineState.self)?.props.start == start && $0.props.start != start }) else { return false }
        if !isSayingStep { announce(step) }
        return true
    }
}

extension PluginRegistrar {
    mutating func startStates() {
        contextMenuForCanvas {
            MenuItems(in: StateMenuGroup.self, id: "start-state") { subject in
                let states = subject.shapes.compactMap { subject.editor.document[$0]?.typed(as: MachineState.self) }
                if !states.isEmpty {
                    let areStarts = states.allSatisfy(\.props.start)
                    MenuItem(StateStyle.startItem, in: StateMenuGroup.self, id: "start-state", isChecked: { _ in areStarts },
                             stepName: areStarts ? StateStyle.clearStartStep : StateStyle.makeStartStep) { ids, editor in
                        editor.toggleStart(ids)
                    }
                }
            }
        }
        func states(_ target: SlashTarget, _ editor: CanvasEditor) -> [ShapeID] {
            guard case .selection(let ids) = target else { return [] }
            return ids.filter { editor.document[$0]?.kind == MachineState.kind }
        }
        // One command each way, as `/lock` and `/unlock` are, so its step says which it was.
        for (name, step, clears) in [("start-state", StateStyle.makeStartStep, false), ("clear-start-state", StateStyle.clearStartStep, true)] {
            selectionSlashCommand(.atOnce(name, step: step, when: { target, editor in
                let states = states(target, editor)
                let areStarts = states.allSatisfy { editor.document[$0]?.typed(as: MachineState.self)?.props.start == true }
                return !editor.isBoardReadOnly && !states.isEmpty && areStarts == clears
            }) { target, _, editor in
                editor.toggleStart(states(target, editor))
            })
        }
    }
}
