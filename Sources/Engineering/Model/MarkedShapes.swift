import Canvas

// What on the board shown is marked: each card and arrow that says something is to become of it, or of a row of its.

extension AnyShapeRecord {
    /// What a card of the kit's says is to become of row `part`.
    func diff(ofRow part: PartID) -> Diff? {
        if let code = typed(as: CodeClass.self)?.props { return code.methods.first { $0.id == part }?.diff }
        if let type = typed(as: TypeCard.self)?.props { return type.fields.first { $0.id == part }?.diff }
        if let api = typed(as: API.self)?.props { return api.endpoints.first { $0.id == part }?.diff }
        if let table = typed(as: DatabaseTable.self)?.props { return table.columns.first { $0.id == part }?.diff ?? table.rules.first { $0.id == part }?.diff }
        return nil
    }

    /// Whether it says something is to become of it, or of a row of its.
    var isMarked: Bool { diff != nil || !marks.isEmpty }

    /// Everything a card says is to become of it and its rows: what the arrows at it are worked out from.
    var marks: [PartID?: Diff] {
        var marks: [PartID?: Diff] = [:]
        marks[nil] = diff
        if let code = typed(as: CodeClass.self)?.props { for row in code.methods where row.diff != nil { marks[row.id] = row.diff } }
        if let type = typed(as: TypeCard.self)?.props { for row in type.fields where row.diff != nil { marks[row.id] = row.diff } }
        if let api = typed(as: API.self)?.props { for row in api.endpoints where row.diff != nil { marks[row.id] = row.diff } }
        if let table = typed(as: DatabaseTable.self)?.props {
            for row in table.columns where row.diff != nil { marks[row.id] = row.diff }
            for row in table.rules where row.diff != nil { marks[row.id] = row.diff }
        }
        return marks
    }
}

/// The shapes of the board shown that say something is to become of them, or of a row of theirs: what there is to apply or discard, and
/// the cards that show it far zoomed out, where no row is drawn. Looked for across the board the first time it's asked for, then kept
/// by what each commit names.
@MainActor
final class MarkedShapes {
    private unowned let editor: CanvasEditor
    private var found: Set<ShapeID>?

    init(editor: CanvasEditor) { self.editor = editor }

    /// Whether `shape` is one, as a drawing asks: true of one on no board shown (a picture of a board, a subboard's preview), which is
    /// looked at itself.
    static func has(_ shape: ShapeID, _ shapes: ShapeContext) -> Bool {
        guard let marked = shapes.service(MarkedShapes.self), marked.editor.document[shape] != nil else { return true }
        return marked.ids.contains(shape)
    }

    var ids: Set<ShapeID> {
        if let found { return found }
        let marked = Set(editor.document.shapes.lazy.filter(\.isMarked).map(\.id))
        found = marked
        return marked
    }
}

extension MarkedShapes: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard found != nil else { return }
        if changes.replacedDocument { return found = nil }
        found?.subtract(changes.removed)
        for id in changes.added.union(changes.changed).subtracting(changes.moved) {
            if editor.document[id]?.isMarked == true { found?.insert(id) } else { found?.remove(id) }
        }
    }

    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) { found = nil }
}
