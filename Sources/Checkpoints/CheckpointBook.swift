import Canvas
import Foundation

/// The checkpoints of one editor's file, oldest first, at most `CheckpointStyle.kept`: each a state of the file
/// (`FileState`) to rewind to, kept while the file is open. And what the person changed since each, so a rewind that would
/// take a change of theirs back says so rather than make it: every commit an agent didn't make (`ChangeSet.byAgent`) is the
/// person's, a ⌘Z of theirs among them (but not of an agent's step, `restoredAgentStep`), and it counts the last of them that
/// touched each shape, made each shape and set each file value.
/// With no checkpoint it keeps nothing.
@MainActor
final class CheckpointBook {
    struct Checkpoint {
        let id: String
        let name: String?
        let made: Date
        /// Takes in what comes from outside the file, so a rewind takes back nothing of it.
        var state: FileState
        /// The person's commits counted when it was made: what they changed after it is counted past it.
        let mark: Int
    }

    private(set) var checkpoints: [Checkpoint] = []
    /// The person's commits counted so far.
    private var count = 0
    /// The last of them that touched each shape, that brought each into the file, and that set each file value.
    private var touched: [ShapeID: Int] = [:]
    private var brought: [ShapeID: Int] = [:]
    private var values: [PropertyKey: Int] = [:]

    /// A checkpoint of the file as it is now, named `name`; the oldest it lets go of to keep at most `kept`, if it did.
    func make(named name: String?, in editor: CanvasEditor, now: Date = Date()) -> (made: Checkpoint, dropped: Checkpoint?) {
        var id = CheckpointStyle.newID()
        while checkpoints.contains(where: { $0.id == id }) { id = CheckpointStyle.newID() }
        let made = Checkpoint(id: id, name: name, made: now, state: editor.fileState(), mark: count)
        checkpoints.append(made)
        guard checkpoints.count > CheckpointStyle.kept else { return (made, nil) }
        let dropped = checkpoints.removeFirst()
        forget(upTo: checkpoints.first?.mark ?? count)
        return (made, dropped)
    }

    func checkpoint(_ id: String) -> Checkpoint? { checkpoints.first { $0.id == id } }

    /// What a rewind to `checkpoint` (whose `changes` they are) would take back of the person's: the shapes it would change
    /// that they changed since, and the file's values. A shape the checkpoint has is theirs when they changed it since; one
    /// it hasn't, only when they brought it in (one an agent made goes, whatever they did to it since).
    func theirs(_ checkpoint: Checkpoint, changes: ChangeSet) -> (shapes: [ShapeID], values: [PropertyKey]) {
        let since = { (last: Int?) in last.map { $0 > checkpoint.mark } ?? false }
        let shapes = changes.shapeIDs.union(changes.elsewhere).filter { id in
            guard since(touched[id]) else { return false }
            return checkpoint.state.file.record(id) != nil || since(brought[id])
        }
        let keys = changes.fileValues.filter { since(values[$0]) }
        return (shapes.sorted { $0.description < $1.description }, keys.sorted { $0.rawValue < $1.rawValue })
    }

    /// Lets go of what no checkpoint asks of: what the person did before the oldest was made (all of it, with none).
    private func forget(upTo mark: Int) {
        touched = touched.filter { $0.value > mark }
        brought = brought.filter { $0.value > mark }
        values = values.filter { $0.value > mark }
    }
}

extension CheckpointBook: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        // An agent's step undone or redone, by anyone, changes what was the agent's: none of it is the person's.
        guard !checkpoints.isEmpty else { return }
        // What came from outside (a calendar's meetings) is nobody's to take back: the states kept have it too.
        if changes.fromOutside {
            for index in checkpoints.indices { checkpoints[index].state = editor.takingIn(changes, into: checkpoints[index].state) }
            return
        }
        guard !changes.byAgent, !changes.restoredAgentStep else { return }
        count += 1
        for id in changes.shapeIDs.union(changes.elsewhere) {
            touched[id] = count
            if changes.before(id) == nil { brought[id] = count }
        }
        for key in changes.fileValues { values[key] = count }
    }
}

extension CanvasEditor {
    /// The file's checkpoints (Checkpoints' service), when its plugin is installed.
    var checkpoints: CheckpointBook? { service(CheckpointBook.self) }
}
