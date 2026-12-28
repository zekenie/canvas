import Canvas
import Formulas
import Foundation
import Topology
import Types

// What a shape answers to in a formula and what stands in it, as the list of suggestions needs it: the values it has (its types' and its
// own), the rows its relationships give it, what each list of it (`inside`, `incoming`, a row) holds, and so the names of what those hold.
// Read once, and again once the file has changed under the field: which shape a type's formula is tried on off the main actor, and what
// the shape's lists hold by the engine, so a letter finds it all there.

/// A value: what it is called, what it is kept under, what it is.
struct NamedValue: Equatable {
    var label: String
    var key: String
    var kind: FormulaKind
    /// Whether a formula gives it.
    var hasFormula = false
    /// How many of the shapes it was met in have it.
    var count = 1
}

/// A row a relationship gives, and the values of what is at its far end.
struct NamedRow: Equatable {
    var label: String
    /// Whether it holds several shapes.
    var isMany: Bool
    /// The names of what is at its far end, one for each kind of shape.
    var keys: [FormulaNamesKey]
}

/// The names a kind of shape, or some shapes, answer to.
struct NameSet: Equatable {
    var values: [NamedValue] = []
    var rows: [NamedRow] = []

    /// The names that say a number, the one most of them have first.
    var numbers: [String] { labels(of: .number) }

    /// The names that say a value of a kind, the one most of them have first.
    func labels(of kind: FormulaKind) -> [String] {
        values.filter { $0.kind == kind }.enumerated().sorted { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }.map(\.element.label)
    }

    mutating func add(_ other: NameSet) {
        for value in other.values {
            if let at = values.firstIndex(where: { SuggestionReading.plain($0.label) == SuggestionReading.plain(value.label) }) {
                values[at].count += value.count
            } else {
                values.append(value)
            }
        }
        for row in other.rows where !rows.contains(where: { $0.label == row.label }) { rows.append(row) }
    }
}

@MainActor
final class SuggestionFacts {
    /// The shape a formula is tried on, and the names it answers to; no shape where a type has none.
    let sample: ShapeID?
    /// Some shapes of the type a formula is for, as `TypeShapes` orders them; the shape itself for its own.
    let shapes: [ShapeID]
    let key: FormulaNamesKey
    let names: FormulaNames?
    let index: FormulaIndex
    /// Weak: a name is worked out by pointing over several waits, and reads these after them, when the window may have closed.
    private weak var editor: CanvasEditor?
    /// What each list of the sample holds, by its name: its rows and what every shape has.
    private var held: [String: [ShapeID]] = [:]

    /// The most types of a file whose names a path may be of where nothing says which it leads to.
    static let mostTypes = 24
    /// The most shapes looked into for a list's names.
    static let mostHeld = 60

    /// What the shape, or a shape of the type, answers to, and what the engine says each list of it holds. Nil once the editor has gone or the
    /// task is cancelled.
    static func read(_ key: FormulaNamesKey, for shape: ShapeID, ofType giver: ShapeID?, index: FormulaIndex, editor: CanvasEditor) async -> SuggestionFacts? {
        var shapes = [shape]
        if let giver {
            guard let literal = editor.topology?.snapshot(.literal), let resolved = editor.topology?.snapshot() else { return nil }
            shapes = await TypeShapes.first(mostHeld, of: giver, types: editor.types?.types ?? [], in: literal, readIn: resolved)
        }
        let facts = SuggestionFacts(shapes: shapes, key: key, index: index, editor: editor)
        guard let sample = facts.sample else { return Task.isCancelled ? nil : facts }
        var labels: [String] = []
        for label in (facts.names?.rows.map(\.label) ?? []) + FormulaNames.everyShapesLists where !labels.contains(label) { labels.append(label) }
        let asks = labels.map { FormulaAsk(FormulaText("count(\(FormulaText.saying($0)))", order: .labelsFirst), on: sample) }
        guard let told = await index.workings(asks), !Task.isCancelled else { return nil }
        for (label, evaluation) in zip(labels, told) { facts.held[label.lowercased()] = evaluation.working?.reads.first?.items.compactMap(\.shape) ?? [] }
        return facts
    }

    private init(shapes: [ShapeID], key: FormulaNamesKey, index: FormulaIndex, editor: CanvasEditor) {
        self.shapes = shapes
        sample = shapes.first
        self.key = key
        self.index = index
        self.editor = editor
        names = index.names(for: key)
    }

    // MARK: Names

    private func kind(of value: FormulaValue) -> FormulaKind {
        switch value {
        case .number: .number
        case .day: .day
        case .yes: .yesNo
        case .text: .text
        case .blank, .shape, .list, .group: .any
        }
    }

    /// What a type or a list of types says shapes have.
    func set(of key: FormulaNamesKey) -> NameSet {
        guard let names = index.names(for: key) else { return NameSet() }
        let rows = names.rows.map { row in
            // A row holds several where arrows come in at it, and at either end of a relationship between two of one type.
            let isBetweenTwo = row.far.contains { !Set($0.givers).isDisjoint(with: key.givers) }
            return NamedRow(label: row.label, isMany: isBetweenTwo || row.searches.count > 1 || row.searches.contains { !$0.nearIsStart }, keys: row.far)
        }
        return NameSet(values: names.values.map { NamedValue(label: $0.label, key: $0.key, kind: $0.kind, hasFormula: $0.formula != nil) }, rows: rows)
    }

    /// What a shape has of its own besides what its types say.
    private func own(of record: AnyShapeRecord, besides given: Set<String>) -> [NamedValue] {
        let typed = index.typedKeys(of: record)
        let worked = index.answers(of: record.id).keys.sorted().filter { !typed.contains($0) && !$0.hasPrefix("$") }
        let own = (typed + worked).filter { !$0.isEmpty && !given.contains($0) }.map { key in
            NamedValue(label: FormulaText.words(ofKey: key), key: key, kind: kind(of: index.value(in: key, on: record) ?? .blank), hasFormula: index.sources(of: record.id)[key] != nil)
        }
        return own + index.liveNames(of: record).filter { live in !given.contains(live.key) && !own.contains { $0.key == live.key } }.map { live in
            NamedValue(label: FormulaText.words(ofKey: live.key), key: live.key, kind: live.kind, hasFormula: false)
        }
    }

    /// What one shape answers to: its types' and its own.
    func set(of shape: ShapeID) -> NameSet {
        guard let record = editor?.shape(inFile: shape), let key = index.key(of: record) else { return NameSet() }
        var set = self.set(of: key)
        set.values += own(of: record, besides: Set(set.values.map(\.key)))
        return set
    }

    /// What the sample answers to.
    private(set) lazy var sampleSet: NameSet = sample.map { set(of: $0) } ?? set(of: key)

    /// What some shapes answer to, a value counted by how many of them have it: those of a frame among them are looked into.
    func set(of shapes: [ShapeID]) -> NameSet {
        var set = NameSet(), seen = Set<ShapeID>(), todo = shapes.prefix(Self.mostHeld).map { $0 }, looked = 0
        while !todo.isEmpty, looked < Self.mostHeld {
            let shape = todo.removeFirst()
            guard seen.insert(shape).inserted else { continue }
            looked += 1
            set.add(self.set(of: shape))
            if let editor, let kind = editor.shape(inFile: shape)?.kind, editor.registry.containingKinds.contains(kind) {
                todo += (editor.topology?.children(of: shape) ?? []).filter { child in editor.shape(inFile: child).map { index.key(of: $0) != nil } ?? false }
            }
        }
        return set
    }

    /// The names of what is at the far end of a row.
    func far(of row: NamedRow) -> NameSet {
        var far = NameSet()
        for key in row.keys { far.add(set(of: key)) }
        return far
    }

    /// What the sample's list called so holds.
    func list(_ label: String) -> [ShapeID] { held[label.lowercased()] ?? [] }

    /// What the shapes of a list answer to, read once.
    func set(ofList label: String) -> NameSet {
        if let kept = heldSets[label.lowercased()] { return kept }
        let set = set(of: list(label))
        heldSets[label.lowercased()] = set
        return set
    }

    private var heldSets: [String: NameSet] = [:]

    /// The formulas the values of the shape have, its own and its types', as it words them.
    private(set) lazy var formulas: [String] = {
        let given = names?.values.compactMap(\.formula) ?? [], own = sample.flatMap { editor?.shape(inFile: $0)?[FormulasProperty.self]?.bySlot.values.compactMap(\.formula) } ?? []
        return (given + own).map { index.worded($0, for: key).text }
    }()

    /// The numbers its shapes have under each name that says one, for what is said by where most of them stand.
    func numbers(of values: [NamedValue]) -> [String: [Double]] {
        guard !key.givers.isEmpty else { return [:] }
        var found: [String: [Double]] = [:]
        for shape in shapes {
            guard let record = editor?.shape(inFile: shape) else { continue }
            for value in values where value.kind == .number {
                if case .number(let number)? = index.value(in: value.key, on: record) { found[value.label, default: []].append(number) }
            }
        }
        return found
    }

    /// What the types of the file are called, in order.
    private(set) lazy var typeTitles: [String] = types.map(\.title)

    private lazy var types: [(title: String, id: ShapeID)] = (editor?.types?.types ?? []).compactMap { id in editor?.types?.name(of: id).map { (title: $0, id: id) } }
        .sorted { ($0.title, $0.id.rawValue.uuidString) < ($1.title, $1.id.rawValue.uuidString) }

    /// What the shapes of a few types of the file answer to, each type's apart.
    private(set) lazy var everyType: [NameSet] = types.prefix(Self.mostTypes).map { set(of: FormulaNamesKey([$0.id])) }

    /// What any shape of a type may answer to.
    private lazy var anyType: NameSet = everyType.reduce(into: NameSet()) { $0.add($1) }

    // MARK: Where a path leads

    /// What can be named at a place: the shape's own names, what a path before it leads to, or in a test in brackets the names of the thing
    /// tested. Nil where a name on the way leads nowhere. `found`: what a query in braces finds, empty while nobody knows.
    func names(at spot: NameSpot, found: (String) -> [ShapeID]) -> NameSet? {
        var item: NameSet?
        if spot.isInner {
            for path in spot.tested {
                guard let next = follow(path, from: item, found: found) else { return nil }
                item = next
            }
        }
        return follow(spot.path, from: item, found: found)
    }

    /// What a path of names leads to, from the sample or from the thing a test is of.
    func follow(_ path: NamePath, from item: NameSet? = nil, found: (String) -> [ShapeID] = { _ in [] }) -> NameSet? {
        var steps = path.steps[...], current = item ?? sampleSet, isSample = item == nil
        if let query = path.query {
            let shapes = found(query)
            (current, isSample) = (shapes.isEmpty ? anyType : set(of: shapes), false)
        } else if steps.first?.lowercased() == "me" {
            steps.removeFirst()
            (current, isSample) = (sampleSet, true)
        }
        for name in steps {
            let plain = SuggestionReading.plain(name)
            if let row = current.rows.first(where: { SuggestionReading.plain($0.label) == plain }) {
                var far = far(of: row)
                if isSample {
                    let shapes = set(ofList: row.label)
                    for value in shapes.values where !far.values.contains(where: { SuggestionReading.plain($0.label) == SuggestionReading.plain(value.label) }) { far.values.append(value) }
                    for (at, value) in far.values.enumerated() { if let counted = shapes.values.first(where: { $0.key == value.key }) { far.values[at].count = counted.count } }
                }
                current = far
            } else if FormulaNames.everyShapesLists.contains(where: { SuggestionReading.plain($0) == plain }) {
                current = isSample ? set(ofList: name) : anyType
            } else {
                return nil
            }
            isSample = false
        }
        return current
    }
}

/// The shapes a type's formula is for, read off the main actor: there may be thousands.
enum TypeShapes {
    /// The shapes that are of the type or of one built on it. `topology` has the edges as they are written.
    nonisolated private static func all(of type: ShapeID, types: Set<ShapeID>, in topology: TopologySnapshot) -> [ShapeID] {
        var seen: Set<ShapeID> = [type], todo = [type], found: [ShapeID] = []
        while let next = todo.popLast() {
            for edge in topology.edges(of: next, .incoming, types: .only(IsAEdge.id)) where seen.insert(edge.carrier).inserted {
                if types.contains(edge.carrier) { todo.append(edge.carrier) } else { found.append(edge.carrier) }
            }
        }
        return found
    }

    /// Some of them: the one with the most shapes in it and arrows at it, which is the one a formula has the most to read from, the first in the
    /// file of several; then the rest as they stand in the file. `reading` has the edges through their pills.
    @concurrent
    nonisolated static func first(_ count: Int, of type: ShapeID, types: Set<ShapeID>, in topology: TopologySnapshot, readIn reading: TopologySnapshot) async -> [ShapeID] {
        let found = all(of: type, types: types, in: topology).map { id in
            (id: id, weight: reading.children(of: id).count + reading.carrierCount(at: id), place: reading.fileOrderKey(of: id) ?? [])
        }
        func comesFirst(_ a: [Int], _ b: [Int]) -> Bool { a.lexicographicallyPrecedes(b) }
        guard let most = found.min(by: { $0.weight != $1.weight ? $0.weight > $1.weight : comesFirst($0.place, $1.place) }) else { return [] }
        return [most.id] + found.filter { $0.id != most.id }.sorted { comesFirst($0.place, $1.place) }.prefix(count - 1).map(\.id)
    }

    /// A few of them that a shape is a step or some away from, the nearest first: by its arrows either way, what holds it and what it holds.
    @concurrent
    nonisolated static func near(_ shape: ShapeID, of type: ShapeID, types: Set<ShapeID>, in topology: TopologySnapshot, readIn reading: TopologySnapshot) async -> [ShapeID] {
        let wanted = Set(all(of: type, types: types, in: topology))
        var seen: Set<ShapeID> = [shape], front = [shape], found: [ShapeID] = []
        for _ in 0..<InPlaceWriting.routeDepth {
            var next: [ShapeID] = []
            for at in front {
                let around = reading.neighbors(of: at).values.flatMap { $0 } + (reading.parent(of: at).map { [$0] } ?? []) + reading.children(of: at)
                for id in around where next.count < mostWalked && !types.contains(id) && seen.insert(id).inserted { next.append(id) }
            }
            found += next.filter(wanted.contains)
            if found.count >= few { break }
            front = next
        }
        return Array(found.prefix(few))
    }

    private static let few = 4
    private static let mostWalked = 400
}
