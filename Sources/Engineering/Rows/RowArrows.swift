import Canvas
import LineRows
import Topology

/// Which rows of a shape an arrow is at, either end of it: what a fold keeps of a kind whose rows do something (an API's endpoints
/// under no header, a class's methods), so folded it shows the way through it and nothing else. Read from Topology's edges with their
/// parts, as drawn (an arrow at a pill for the row on another board is that board's), kept for each shape asked about, and worked out
/// again only once a connection at it changed. A fold asks it; a shape shown whole costs nothing.
@MainActor
final class RowArrows {
    private unowned let editor: CanvasEditor
    private var following: TopologyFollowing?
    private weak var rowFolds: RowFolds?
    /// Each row an arrow is at, and those arrows.
    private var kept: [ShapeID: [PartID: Set<ShapeID>]] = [:]
    private var step = StepArrows()

    init(editor: CanvasEditor) {
        self.editor = editor
        rowFolds = editor.rowFolds
        following = editor.topology?.follow { [weak self] change in self?.heard(change) }
    }

    private func heard(_ change: TopologyChange) {
        // The folds are the only ones that ask.
        guard let folds = rowFolds, !folds.folded.isEmpty else { return kept.removeAll() }
        if change.cause == .rebuild {
            kept.removeAll()
            folds.marksMayHaveChanged(folds.folded)
            return
        }
        guard let topology = editor.topology else { return }
        let touched = change.touched(types: .all, in: topology.types)
        for id in touched { kept[id] = nil }
        folds.marksMayHaveChanged(touched)
    }

    private func held(_ shape: ShapeID) -> [PartID: Set<ShapeID>] {
        if let rows = kept[shape] { return rows }
        var rows: [PartID: Set<ShapeID>] = [:]
        editor.topology?.forEachEdge(of: shape, view: .literal) { edge in
            guard edge.isConnection else { return }
            if edge.source == shape, let part = edge.sourcePart { rows[part, default: []].insert(edge.carrier) }
            if edge.target == shape, let part = edge.targetPart { rows[part, default: []].insert(edge.carrier) }
        }
        kept[shape] = rows
        return rows
    }

    /// The rows of `shape` an arrow is at, as `reading` reads the file: mid-step, those at the arrows the step wrote as well, and
    /// without those whose every arrow it deleted or moved away.
    func rows(of shape: ShapeID, in reading: LayoutReading) -> Set<PartID> {
        let committed = held(shape)
        guard !reading.isCommitted, !reading.changes.isEmpty else { return Set(committed.keys) }
        step.read(reading, registry: editor.registry) { _ in true }
        var rows = Set(committed.filter { !$0.value.isSubset(of: step.names) }.keys)
        for edge in step.edges.values.joined() {
            if edge.source == shape, let part = edge.sourcePart { rows.insert(part) }
            if edge.target == shape, let part = edge.targetPart { rows.insert(part) }
        }
        return rows
    }
}

extension RowArrows: EditorService {
    /// Another file read in: nothing kept is its.
    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        if change.isFileReplaced { kept.removeAll() }
    }
}
