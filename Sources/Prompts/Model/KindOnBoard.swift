import Canvas

/// The shapes of one kind on the board shown, kept from commit to commit, for what a drag asks at every event: on a board with none it
/// costs nothing, and the shape index, which works out what has moved as it's asked, is left alone.
@MainActor
struct KindOnBoard {
    let kind: ShapeKind
    /// Nil until asked for, and after another board is shown or the file is put in place.
    private var held: Set<ShapeID>?

    init(_ kind: ShapeKind) { self.kind = kind }

    mutating func ids(in editor: CanvasEditor) -> Set<ShapeID> {
        if let held { return held }
        let found = Set(editor.document.shapes.lazy.filter { [kind] in $0.kind == kind }.map(\.id))
        held = found
        return found
    }

    mutating func follow(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard held != nil else { return }
        if changes.replacedDocument { return forget() }
        for id in changes.removed { held?.remove(id) }
        for id in changes.added where editor.document[id]?.kind == kind { held?.insert(id) }
        for id in changes.edited where editor.document[id]?.kind == kind { held?.insert(id) }
    }

    mutating func forget() { held = nil }
}
