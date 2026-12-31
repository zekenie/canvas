// The file as it was at a moment, kept to put back as one step: an agent going back to where a turn of its began
// (Checkpoints' `canvas rewind`). Keeping one costs what the file changes after it, since its boards are the file's,
// shared until either is written, as any copy of a board is.

/// An editor's file as it was when `fileState()` was asked: its boards, every shape on them, what was kept aside and its
/// values. Only that editor puts it back (`restore(_:named:byAgent:)`).
public struct FileState: Sendable {
    public let file: CanvasFile
    let of: ObjectIdentifier
}

extension CanvasEditor {
    /// The file as it is now, to put back later.
    public func fileState() -> FileState { FileState(file: storedFile, of: ObjectIdentifier(self)) }

    /// Whether the file is as `state` has it: nothing changed since, or all of it changed back. False for another editor's.
    /// The values Undo leaves alone (`FileProperty.isUndone`) are no part of a state: a restore leaves them as they are.
    public func isAt(_ state: FileState) -> Bool { state.of == ObjectIdentifier(self) && storedFile == keepingValuesOutsideUndo(of: state.file) }

    /// `file` with the values Undo leaves alone as they are here now.
    func keepingValuesOutsideUndo(of file: CanvasFile) -> CanvasFile {
        var file = file
        for key in registry.fileValuesOutsideUndo { file.fileValues[key] = storedFile.fileValues[key] }
        return file
    }

    /// `state` as it would be had what a commit from outside wrote (`ChangeSet.fromOutside`) been so when it was kept, as the
    /// history's steps take such a commit in: what keeps a state to put back asks this as it hears one, so that a restore
    /// puts back only what somebody did. A shape the outside made is in it, one it took out isn't (nor the boards under it),
    /// and one it moved or wrote keeps what somebody changed of it since. `state` itself for another commit or editor.
    public func takingIn(_ changes: ChangeSet, into state: FileState) -> FileState {
        guard changes.fromOutside, state.of == ObjectIdentifier(self) else { return state }
        let before = changes.priorBoards
        var written: [BoardID: Set<ShapeID>] = [:]
        for other in changes.boardsReached.union(before.keys) {
            written[other] = ChangeSet(from: before[other] ?? CanvasDocument(), to: storedFile[other]).shapeIDs
        }
        let news = OutsideNews(written, old: { before[$0] ?? CanvasDocument() }, new: storedFile, fileValues: changes.fileValues,
                               registry: registry, layout: layoutSource)
        return FileState(file: news.taken(into: state.file).file, of: state.of)
    }

    /// What `restore(state)` would do, as its commit would say it: the shapes it would add, change and remove on the board
    /// shown, those it would change on other boards (`elsewhere`), the boards it would bring back or take out, and the file's
    /// values it would set. Nil for another editor's state. Costs what differs: the boards the two share are passed over.
    public func changes(restoring state: FileState) -> ChangeSet? {
        guard state.of == ObjectIdentifier(self) else { return nil }
        return ChangeSet(DocumentDelta(from: storedFile, to: keepingValuesOutsideUndo(of: state.file), on: shownBoard(restoring: state)))
    }

    /// Puts the file back as `state` has it, as one commit and one undo step named `name`, an agent's change unless `byAgent`
    /// says otherwise: the board shown shape by shape, every other board that differs whole, what was kept aside, and the
    /// file's values. Services hear it as any commit, and an undo takes it back. Nothing is read-only to it, as to undo: it
    /// puts back records as they were. If `state` doesn't have the board shown (a subboard made since), the deepest board
    /// on the way down to it that it has is shown first. False, changing nothing, for another editor's state, when nothing may
    /// commit now (a transaction or a change under way), or when a press keeps that board from being shown; true when it put
    /// the file back, or the file was as `state` has it.
    @discardableResult
    public func restore(_ state: FileState, named name: String, byAgent: Bool = true) -> Bool {
        guard state.of == ObjectIdentifier(self), canTransact else { return false }
        guard storedFile != keepingValuesOutsideUndo(of: state.file) else { return true }
        guard showBoard(shownBoard(restoring: state)) else { return false }
        // A step that finishes with something (a held key's nudges) closes, and commits it, first.
        undoHistory.willTransact(coalescing: nil, origin: .ordinary)
        guard canTransact else { return false }
        let delta = DocumentDelta(from: storedFile, to: keepingValuesOutsideUndo(of: state.file), on: board)
        guard !delta.isEmpty else { return true }
        var document = storedDocument
        document.apply(delta)
        var changes = ChangeSet(delta)
        changes.byAgent = byAgent
        changes.priors = ChangeSet.Priors(boards: [(board, storedDocument)] + delta.boards.keys.map { ($0, storedFile[$0]) })
        undoHistory.willCommit(changes, from: storedFile, name: name, coalescing: nil, origin: .ordinary)
        commit(document, changes: changes, applying: delta)
        undoHistory.didCommit()
        return true
    }

    /// The board a restore of `state` is made on: the board shown, if `state` has it, else the deepest on the way down to it
    /// that it has (the root, whatever else it lacks).
    private func shownBoard(restoring state: FileState) -> BoardID {
        boardPath.last { Self.canShow($0, in: state.file, registry: registry) } ?? .root
    }
}
