import Canvas
import Selection
import Topology

/// The states of the file, as a machine: which are ends, read from the board's arrows; and what the text of one being edited does with
/// the keys that go on to another, as a note's does (⇧↩ a new one beside it, Tab and ⇧Tab the next and the one before).
@MainActor
final class StateMachine {
    private unowned let editor: CanvasEditor
    private lazy var topology = editor.topology

    init(editor: CanvasEditor) { self.editor = editor }

    /// Whether nothing is reached from a state and it is reached from one: an arrow comes in from another state, and none goes out to
    /// another. One to itself is no way out, and neither is one to a note about it or to a table. Through a pill, the state it stands for.
    func isEnd(_ id: ShapeID) -> Bool {
        guard let topology else { return false }
        func joins(_ direction: EdgeDirection, far: KeyPath<Edge, ShapeID>) -> Bool {
            topology.hasEdges(of: id, direction) { edge in
                edge.isConnection && edge[keyPath: far] != id && editor.shape(inFile: edge[keyPath: far])?.kind == MachineState.kind
            }
        }
        return joins(.incoming, far: \.source) && !joins(.outgoing, far: \.target)
    }

    /// The same where a state is drawn: false in a drawing with no editor to ask.
    static func isEnd(_ id: ShapeID, _ shapes: ShapeContext) -> Bool { shapes.service(StateMachine.self)?.isEnd(id) == true }

    /// Whether the text of a state being edited has a line under its name with nothing on it: the card keeps room for it.
    func setWaits(_ waits: Bool, for id: ShapeID) { editor.setLayoutInput(StateLayout.waits, waits ? true : nil, for: id) }

    /// ⇧↩: a new state beside `id`, edited; where none can go, `id` shakes. Through a mirror nothing is put down beside it: false, the
    /// mirror shaking and the state still edited.
    func addState(beside id: ShapeID, ending: () -> Void) {
        if let standIn = editor.editingStandIn { return editor.refuseChanges(to: [standIn]) }
        ending()
        if !editor.insert(ToolID(placing: MachineState.kind), beside: [id]) { editor.refuseChanges(to: [id]) }
    }

    /// Tab (`.next`) and ⇧Tab (`.previous`): the next or previous state in reading order, among those in `id`'s container, edited in its
    /// turn; nothing with no other.
    func editState(_ direction: AdjacentDirection, from id: ShapeID) {
        let editor = editor
        guard editor.editingStandIn == nil,
              let next = editor.shape(direction, from: id, among: { $0.kind == MachineState.kind && !editor.isReadOnly($0.id) }) else { return }
        editor.endEditing()
        editor.selectedShapeIDs = [next]
        editor.revealIfOffscreen([next])
        editor.beginEditing(next)
    }
}

extension StateMachine: EditorService {
    func editingDidEnd(_ id: ShapeID, in editor: CanvasEditor) { setWaits(false, for: id) }
}
