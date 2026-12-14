import Canvas
import Titles

/// Which of the kit's shapes name which others in their rows' types (a table's columns, an enum, in the file or not; a class's methods,
/// a type note), and which words those types say (what one made later is found by at rest), so a commit that reaches a shape reads
/// again the ones whose rows say its name, by its id or its name, wherever they are, at the cost of what the commit touched. Built
/// from the file when Find first asks, and followed on every commit after; a file put in place is read afresh.
@MainActor
final class RowTypeUsers {
    private unowned let editor: CanvasEditor
    private var built = false
    /// What each shape with rows names in them, and the words its types say.
    private var named: [ShapeID: (kind: ShapeKind, shapes: Set<ShapeID>, words: Set<String>)] = [:]
    /// For each shape named, and for each word, the shapes whose rows say it.
    private var users: [ShapeID: Set<ShapeID>] = [:]
    private var wordUsers: [String: Set<ShapeID>] = [:]

    init(editor: CanvasEditor) {
        self.editor = editor
    }

    /// The shapes of `kind` whose rows name a shape `changes` reaches (renamed, deleted, restored or made, on any board): by its id, or,
    /// for one `isNamed` takes, by its name, before the commit or after.
    func naming(_ changes: ChangeSet, among kind: ShapeKind, byName isNamed: (AnyShapeRecord) -> Bool = { _ in true }) -> Set<ShapeID> {
        build()
        guard !named.isEmpty else { return [] }
        var found = Set<ShapeID>()
        for id in touched(by: changes) {
            found.formUnion(users[id] ?? [])
            for record in [editor.shape(inFile: id), changes.before(id)].compactMap({ $0 }) where isNamed(record) {
                if let name = editor.registry.title(of: record) { found.formUnion(wordUsers[name] ?? []) }
            }
        }
        return found.filter { named[$0]?.kind == kind }
    }

    /// What a commit reached other than by moving it.
    private func touched(by changes: ChangeSet) -> Set<ShapeID> {
        changes.added.union(changes.removed).union(changes.elsewhere).union(changes.changed.subtracting(changes.moved))
    }

    private func build() {
        guard !built else { return }
        built = true
        named = [:]
        users = [:]
        wordUsers = [:]
        let file = editor.file
        for board in file.everyBoard {
            for record in file[board].shapes { read(record) }
        }
    }

    /// The types a shape's rows say; nil for one with none of the kind.
    private static func types(of record: AnyShapeRecord) -> [TypeRef]? {
        if let table = record.typed(as: DatabaseTable.self) { return table.props.columns.map(\.type) }
        if let code = record.typed(as: CodeClass.self) { return code.props.methods.flatMap { ($0.arguments ?? []).compactMap(\.type) + [$0.returns].compactMap { $0 } } }
        return nil
    }

    /// Takes `record` into the index, or, with no rows that say types, out of it.
    private func read(_ record: AnyShapeRecord?, id: ShapeID? = nil) {
        guard let id = record?.id ?? id else { return }
        if let held = named.removeValue(forKey: id) {
            for shape in held.shapes { Self.drop(id, from: &users, at: shape) }
            for word in held.words { Self.drop(id, from: &wordUsers, at: word) }
        }
        guard let record, let types = Self.types(of: record) else { return }
        // A type by all its words (`Order Status`) and by each word in them (the Refund of `Promise<Refund[]>`).
        let shapes = Set(types.compactMap(\.shape)), said = types.map(\.words).filter { !$0.isEmpty }
        let words = Set(said + said.flatMap { $0.split { !$0.isLetter && !$0.isNumber && $0 != "_" }.map(String.init) })
        guard !shapes.isEmpty || !words.isEmpty else { return }
        named[id] = (record.kind, shapes, words)
        for shape in shapes { users[shape, default: []].insert(id) }
        for word in words { wordUsers[word, default: []].insert(id) }
    }

    private static func drop<Key: Hashable>(_ id: ShapeID, from users: inout [Key: Set<ShapeID>], at key: Key) {
        users[key]?.remove(id)
        if users[key]?.isEmpty == true { users[key] = nil }
    }
}

extension RowTypeUsers: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard built else { return }
        if changes.replacedDocument {
            built = false
            return
        }
        for id in touched(by: changes) { read(editor.shape(inFile: id), id: id) }
    }

    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        if change.isFileReplaced { built = false }
    }
}
