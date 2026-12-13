import Canvas
import Foundation

/// Reads the shapes of a file a little at a time, so no frame walks a file as it opens: a millisecond of the main actor's CPU time a turn,
/// the rest on the turns after. What keeps something of every shape reads the file through one.
@MainActor
final class ShapeSlices {
    private weak var editor: CanvasEditor?
    private let read: @MainActor ([ShapeID]) -> Void
    private var pending: [ShapeID] = []
    private var turn: ScheduledTask?

    /// A slice takes this much of the main actor's CPU time, in nanoseconds.
    private static let time: UInt64 = 1_000_000

    /// `read` is handed each slice's shapes, some of which may have gone since they were asked for.
    init(editor: CanvasEditor, read: @escaping @MainActor ([ShapeID]) -> Void) {
        self.editor = editor
        self.read = read
    }

    /// Begins again, with every shape of the file: the first slice at once.
    func startOver() {
        turn?.cancel()
        turn = nil
        pending = []
        guard let editor else { return }
        editor.withoutObservingDocument { for board in editor.file.everyBoard { pending += editor.file[board].shapes.map(\.id) } }
        readOne()
    }

    /// Puts shapes to read after those waiting: the first slice at once where none are.
    func add(_ ids: Set<ShapeID>) {
        guard !ids.isEmpty else { return }
        pending += ids
        if turn == nil { readOne() }
    }

    private func readOne() {
        turn = nil
        guard let editor else { return }
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        repeat {
            // The clock is read every 16 shapes: reading it costs what reading a short note does.
            let batch = Array(pending.suffix(16))
            pending.removeLast(batch.count)
            read(batch)
        } while !pending.isEmpty && clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start < Self.time
        if !pending.isEmpty { turn = editor.scheduler.schedule(after: .zero) { [weak self] in self?.readOne() } }
    }
}
