import Canvas
import Topology

/// The connections a transaction has written, read off its log (`LayoutReading.changes`) as far as it has been asked: each one's edges
/// as written last, and every shape of the log, so a connection let go of is known. What a folded shape's marks read mid-step, where
/// the editor's own topology is the committed file's (a key typed, a method made with its arrow, in the step that shows it).
@MainActor
struct StepArrows {
    private var run: Int?
    private var cursor = 0
    /// Every shape the step wrote or deleted.
    private(set) var names: Set<ShapeID> = []
    /// The edges of each connection it wrote that is there now, of those asked for.
    private(set) var edges: [ShapeID: [Edge]] = [:]

    /// Reads the entries since the last ask, of a reading of the same run; all of them, of another's. `isOne`: the edges kept.
    mutating func read(_ reading: LayoutReading, registry: Registry, where isOne: (Edge) -> Bool) {
        let log = reading.changes
        if run != reading.runID || cursor > log.count {
            self = StepArrows()
            run = reading.runID
        }
        for id in log[cursor...] {
            names.insert(id)
            let found = reading.shape(inFile: id).map { registry.edges(of: $0).filter { $0.isConnection && isOne($0) } } ?? []
            edges[id] = found.isEmpty ? nil : found
        }
        cursor = log.count
    }
}
