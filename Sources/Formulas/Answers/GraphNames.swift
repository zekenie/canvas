import Canvas
import Foundation
import Queries
import Topology

// What shapes are called, and what names the file has. A name that the shapes a formula reads it off all lack is the formula's slip
// only where no shape of the file has it, and is never a slip for being of the wrong kind while some shape has one of another: so
// what everybody has is kept here, by letters and digits alone, as names are compared.

/// A name some formula asked of everybody.
struct KnownName {
    struct Key: Hashable {
        let plain: String
        /// Whether it is a row's and not a value's.
        let isRow: Bool
    }

    let key: Key
    let node: NodeRef
    /// What the values called so are; none where there are none, and for a row.
    var kinds: [FormulaKind] = []
}

/// The names the file has: the values and the rows its givers define, those kinds have that no board keeps, and what its shapes have values
/// under beside those.
struct FileNames {
    private var given: [String: [FormulaKind]] = [:]
    /// The rows so called, by the arrows that declare every one of them; and every arrow that declares a row.
    private var rows: [String: Set<ShapeID>] = [:]
    private var declaring: Set<ShapeID> = []
    /// What each shape has of its own, for those with any, and how many have one called so.
    private var own: [ShapeID: Set<String>] = [:]
    private var counts: [String: Int] = [:]

    /// Reads a file through. Nil where what the shapes of some key answer to isn't known, `names` having noted which.
    init?(of file: CanvasFile, givers: [FormulaNames], naming: FormulaNaming?, live: FormulaLiveValues, names: (FormulaNamesKey) -> FormulaNames?) {
        given = live.kinds
        for giver in givers {
            for (value, plain) in zip(giver.values, giver.plainValues) {
                for name in Set([plain.label, plain.key]) where given[name]?.contains(value.kind) != true { given[name, default: []].append(value.kind) }
            }
            for (row, plain) in zip(giver.rows, giver.plainRows) {
                let declared = Set(row.declared)
                rows[plain] = rows[plain]?.intersection(declared) ?? declared
                declaring.formUnion(declared)
            }
        }
        guard let naming else { return }
        var isWhole = true
        for board in file.everyBoard {
            for record in file[board].shapes {
                guard let own = naming.ownNames(of: record, names) else {
                    isWhole = false
                    continue
                }
                if !own.isEmpty { _ = put(own, of: record.id) }
            }
        }
        if !isWhole { return nil }
    }

    /// What the values called so are, whoever gives them: each giver's kind, once, and `.any` where a shape has one of its own.
    func kinds(called plain: String) -> [FormulaKind] {
        let given = given[plain] ?? []
        return counts[plain] == nil || given.contains(.any) ? given : given + [.any]
    }

    func hasRow(called plain: String) -> Bool { rows[plain] != nil }

    /// An arrow that declares every row of the file called so; nil where there is none, and where they have none in common.
    func arrow(ofRowsCalled plain: String) -> ShapeID? { rows[plain]?.min { $0.rawValue.uuidString < $1.rawValue.uuidString } }

    func isRowDeclared(by arrow: ShapeID) -> Bool { declaring.contains(arrow) }

    /// Whether a shape has a value of its own called so, that nothing gives it.
    func isOwn(_ plain: String) -> Bool { counts[plain] != nil }

    /// What a shape has of its own now. The names that some shape had and none has any more, and the other way about.
    mutating func put(_ names: Set<String>, of shape: ShapeID) -> [String] {
        let before = own[shape] ?? []
        guard names != before else { return [] }
        own[shape] = names.isEmpty ? nil : names
        var changed: [String] = []
        for name in before where !names.contains(name) {
            let left = counts[name, default: 1] - 1
            counts[name] = left == 0 ? nil : left
            if left == 0 { changed.append(name) }
        }
        for name in names where !before.contains(name) {
            counts[name, default: 0] += 1
            if counts[name] == 1 { changed.append(name) }
        }
        return changed
    }
}

extension FormulaNaming {
    /// What a shape has values under that its givers don't define, in the order its rows have: those something is typed under, then
    /// those only a formula of its own fills.
    func ownKeys(of record: AnyShapeRecord, _ formulas: [String: KeptFormula], defined: Set<String>) -> [String] {
        let typed = typedKeys(record).filter { !defined.contains($0) }
        guard !formulas.isEmpty else { return typed }
        let filled = formulas.filter { $0.value.formula != nil && !$0.key.hasPrefix("$") && !defined.contains($0.key) && !typed.contains($0.key) }
        return typed + filled.keys.sorted()
    }

    /// The same by letters and digits alone; nil where what its givers define isn't known.
    func ownNames(of record: AnyShapeRecord, _ names: (FormulaNamesKey) -> FormulaNames?) -> Set<String>? {
        guard let key = key(record) else { return [] }
        let formulas = record[FormulasProperty.self]?.bySlot ?? [:]
        guard !formulas.isEmpty || !typedKeys(record).isEmpty else { return [] }
        return names(key).map { Set(ownKeys(of: record, formulas, defined: $0.defined).map(FormulaWords.plain)) }
    }
}

extension FormulaGraph {
    // MARK: Titles

    func titleNode(_ shape: ShapeRef) -> NodeRef {
        if let node = shapes[shape].title { return node }
        let node = addNode(.title(shape))
        shapes[shape].title = node
        return node
    }

    /// Looks titles up, all at once. False where the main actor has to say one.
    func settle(titles: [NodeRef]) -> Bool {
        var titled: [NodeRef] = [], ids: [ShapeID] = []
        for node in titles {
            guard case .title(let shape) = nodes[node].role else { continue }
            titled.append(node)
            ids.append(shapes[shape].id)
        }
        guard !titled.isEmpty else { return true }
        do throws(QueryReaderStop) {
            for (node, title) in zip(titled, try file.reader.names(of: ids)) { settle(node, .value(title.map(FormulaValue.text) ?? .blank)) }
            return true
        } catch {
            return stop(for: error)
        }
    }

    // MARK: Names of anybody's

    /// The values called so and what they are, or whether some relationship gives a row, noted as read.
    func everybodys(_ name: String, isRow: Bool) throws(FormulaHalt) -> KnownName {
        let key = KnownName.Key(plain: FormulaWords.plain(name), isRow: isRow)
        let ref = nameRefs[key] ?? {
            let ref = names.next
            names.add(KnownName(key: key, node: addNode(.somewhere(ref))))
            nameRefs[key] = ref
            return ref
        }()
        let node = names[ref].node
        note(node)
        guard nodes[node].mark == .settled || look(for: ref) else { throw .notReady }
        return names[ref]
    }

    private func look(for name: NameRef) -> Bool {
        guard gatherNames(), let fileNames else { return false }
        let key = names[name].key, node = names[name].node, before = names[name].kinds
        names[name].kinds = key.isRow ? [] : fileNames.kinds(called: key.plain)
        // One whose values are of other kinds than they were is read for what they are.
        if names[name].kinds != before, nodes[node].changedAt != 0 { changed(node) }
        settle(node, .value(.yes(key.isRow ? fileNames.hasRow(called: key.plain) : !names[name].kinds.isEmpty)))
        return true
    }

    /// Has the names of the file at hand. False where the run has to stop for them.
    private func gatherNames() -> Bool {
        guard fileNames == nil else { return true }
        guard let givers else {
            questions.isAskingGivers = true
            pause = .question
            return false
        }
        guard limit.allows(Cost.reached * file.size) else {
            pause = .time
            return false
        }
        fileNames = FileNames(of: file.reader.file, givers: givers.compactMap { keys[$0].names }, naming: rules.naming, live: rules.live) { names(key($0)) }
        guard fileNames != nil else {
            pause = .question
            return false
        }
        return true
    }

    /// Every name is looked for again: what some giver gives has changed, or the file has.
    func lookForNamesAgain() {
        // Where they are still to be gathered, whatever asked for one still waits for it.
        guard fileNames != nil else { return }
        fileNames = nil
        unnamed = []
        for name in nameRefs.values { unsettled.append(names[name].node) }
    }

    /// Looks at the shapes a change wrote: one may have a value whose name nobody had, or have been the last to have one.
    private func renameWritten() -> Bool {
        guard fileNames != nil else { return true }
        for id in unnamed {
            let own: Set<String>
            if let record = file.topology.shape(id), let naming = rules.naming {
                guard let known = naming.ownNames(of: record, { names(key($0)) }) else {
                    pause = .question
                    return false
                }
                own = known
            } else {
                own = []
            }
            unnamed.remove(id)
            for plain in fileNames?.put(own, of: id) ?? [] {
                if let name = nameRefs[KnownName.Key(plain: plain, isRow: false)] { unsettled.append(names[name].node) }
            }
        }
        return true
    }

    /// Looks up again the titles and the names a change may have changed. False where it has to stop.
    func settleNames() -> Bool {
        guard renameWritten() else { return false }
        guard !unsettled.isEmpty else { return true }
        let titles = unsettled.filter { if case .title = nodes[$0].role { true } else { false } }
        guard settle(titles: titles) else { return false }
        for node in unsettled { if case .somewhere(let name) = nodes[node].role, !look(for: name) { return false } }
        unsettled = []
        return true
    }
}
