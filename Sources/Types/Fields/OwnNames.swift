import Canvas
import Topology

/// Which shapes go by each name they have a value of their own under (`OwnValues`): whose else a name is when it is changed on one, and what the
/// next value of a shape is most likely called. Read off the file in slices as it opens, and kept by what each commit changes.
@MainActor
public final class OwnNames {
    private weak var editor: CanvasEditor?
    private var holders: [String: Set<ShapeID>] = [:]
    private var names: [ShapeID: [String]] = [:]
    /// The name a value was last given on the board, since the file was opened.
    private var last: String?
    private var slices: ShapeSlices?

    init(editor: CanvasEditor) {
        self.editor = editor
        slices = ShapeSlices(editor: editor) { [weak self] in self?.take($0) }
        editor.types?.onChange { [weak self] change in self?.typesChanged(change) }
        slices?.startOver()
    }

    /// The shapes that have a value of their own under this name.
    public func shapes(with key: String) -> Set<ShapeID> { holders[key] ?? [] }

    /// What the next value of a shape is most likely called: the name most used by the shapes that point at it, else the one a value was
    /// last given, else the one most shapes of its board go by. Never one the shape has already; nil where there is none to offer.
    public func likely(for shape: ShapeID) -> String? {
        guard let editor, let record = editor.shape(inFile: shape), let book = editor.fieldBook else { return nil }
        let taken = Set(book.all(of: record).map(\.field.name))
        func mostUsed(by shapes: some Sequence<ShapeID>) -> String? {
            var counts: [String: Int] = [:]
            for id in shapes where id != shape { for name in names[id] ?? [] where !taken.contains(name) { counts[name, default: 0] += 1 } }
            return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        }
        let pointing = editor.topology?.edges(of: shape, .incoming).filter(\.isConnection).map(\.source) ?? []
        if let name = mostUsed(by: Set(pointing)) { return name }
        if let last, !taken.contains(last), holders[last] != nil { return last }
        guard let board = editor.file.board(containing: shape) else { return nil }
        return mostUsed(by: names.keys.filter { editor.file.board(containing: $0) == board })
    }

    private func take(_ ids: some Sequence<ShapeID>, isAdding: Bool = false) {
        guard let editor, let book = editor.fieldBook else { return }
        for id in ids {
            let now = editor.shape(inFile: id).map { OwnValues.keys(of: $0, given: book.fields(of: $0)).filter { !$0.isEmpty } } ?? [], before = names[id] ?? []
            guard now != before else { continue }
            names[id] = now.isEmpty ? nil : now
            for name in before where !now.contains(name) {
                holders[name]?.remove(id)
                if holders[name]?.isEmpty == true { holders[name] = nil }
            }
            for name in now where !before.contains(name) {
                holders[name, default: []].insert(id)
                if isAdding { last = name }
            }
        }
    }

    /// A field a type gains or loses is no longer, or is now, a value of their own on the shapes that have one so called.
    private func typesChanged(_ change: TypeChange) {
        guard let index = editor?.types else { return }
        if change.everything { slices?.startOver() } else { slices?.add(index.affected(by: change.types)) }
    }
}

extension OwnNames: EditorService {
    public func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard !changes.replacedDocument else { return }
        var ids = changes.added.union(changes.changed.subtracting(changes.moved)).union(changes.elsewhere)
        ids.formUnion(changes.removed)
        if !ids.isEmpty { take(ids, isAdding: !changes.restoredStep) }
    }

    public func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        guard change.isFileReplaced else { return }
        (holders, names, last) = ([:], [:], nil)
        slices?.startOver()
    }
}

extension CanvasEditor {
    /// Which shapes go by each name of their own (`OwnNames`); nil without TypesPlugin.
    public var ownNames: OwnNames? { service(OwnNames.self) }
}
