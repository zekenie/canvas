import Canvas

/// What the formulas of one shape came to: what the graph hands the service, and the service the faces.
struct ShapeAnswers: Equatable, Sendable {
    /// One formula of a slot.
    struct Layer: Equatable, Sendable {
        let source: FormulaSource
        /// Nil until it has come to something.
        let outcome: Outcome?
    }

    /// A slot some formula fills.
    struct Slot: Equatable, Sendable {
        /// Whether a typed value stands over them all.
        var isTyped: Bool
        /// The nearest first: the shape's own formula, then its giver's.
        let layers: [Layer]
        /// Whether a formula that comes to nothing gives way to the next (a property: `$color`).
        let givesWay: Bool
        /// Whether the formulas are checks (`FormulaNames.Check`): each giver's stands, whatever another's came to.
        let isCheck: Bool

        /// Which layer shows: nil where a typed value does, or where every one gave way to what the giver gives.
        var showing: Int? {
            guard !isTyped else { return nil }
            return layers.firstIndex { !(givesWay && $0.outcome?.isBlank ?? false) }
        }

        /// The layers that stand under what shows.
        var covered: ArraySlice<Layer> { isTyped ? layers[...] : layers[(showing.map { $0 + 1 } ?? layers.count)...] }

        /// Whether what some layer came to is said with a shape's title.
        func names(_ shape: ShapeID) -> Bool { layers.contains { $0.outcome?.named.contains(shape) ?? false } }
    }

    var slots: [String: Slot] = [:]

    /// The shapes whose titles what they came to is said with.
    var named: Set<ShapeID> {
        var named: Set<ShapeID> = []
        for slot in slots.values { for layer in slot.layers { if let outcome = layer.outcome { named.formUnion(outcome.named) } } }
        return named
    }

    /// The slots that are not the same in both, whichever of them has it.
    func changes(from before: ShapeAnswers?) -> Set<String> {
        guard let before else { return Set(slots.keys) }
        var changed = Set(slots.filter { before.slots[$0.key] != $0.value }.keys)
        for slot in before.slots.keys where slots[slot] == nil { changed.insert(slot) }
        return changed
    }
}

/// What came of a run: what is not what it was.
struct FormulaFindings: Sendable {
    /// What the formulas of each shape came to; nothing for a shape no formula fills a slot of any more.
    var answers: [ShapeID: ShapeAnswers] = [:]
    /// What is wrong with the formulas of each giver, by slot, before any shape is asked; nothing for one with nothing wrong.
    var slips: [ShapeID: [String: FormulaProblem]] = [:]
}

extension FormulaGraph {
    /// Whatever is not what was last taken.
    func takeFindings() -> FormulaFindings {
        var findings = FormulaFindings()
        findings.answers.reserveCapacity(moved.count)
        moved.forEach { shape in findings.answers[shapes[shape].id] = answers(of: shape) }
        moved = RefSet()
        movedKeys.forEach { ref in if let giver = keys[ref].key.givers.first { findings.slips[giver] = slips(of: giver) } }
        movedKeys = RefSet()
        return findings
    }

    /// What is wrong with a giver's formulas, by slot, as their checks last came out.
    func slips(of giver: ShapeID) -> [String: FormulaProblem] {
        let key = self.key(FormulaNamesKey([giver]))
        var slips: [String: FormulaProblem] = [:]
        for given in keys[key].given where given.source == .giver(giver) {
            if case .problem(let slip) = nodes[checkNode(given.text, for: key)].outcome { slips[slots[given.slot].name] = slip }
        }
        return slips
    }

    /// The checks of a giver's formulas; nil until its names are known.
    func checks(of giver: ShapeID) -> [NodeRef]? {
        let key = self.key(FormulaNamesKey([giver]))
        guard names(key) != nil else { return nil }
        return keys[key].given.filter { $0.source == .giver(giver) }.map { checkNode($0.text, for: key) }
    }

    /// The formulas that fill a shape's slots; nil until its givers' names are known.
    func formulaNodes(of shape: ShapeRef) -> [NodeRef]? {
        guard shapes[shape].isRead || read(shape) else { return nil }
        return shapes[shape].cells.flatMap { cells[$0].formulas.map { formulas[$0].node } }
    }

    /// The slots formulas fill on the shapes whose answers may have moved since this was last asked, and of the givers whose
    /// formulas' slips may have.
    func takeMayHaveMoved() -> [ShapeID: Set<String>] {
        var slots: [ShapeID: Set<String>] = [:]
        moved.forEach { shape in slots[shapes[shape].id] = Set(shapes[shape].cells.map { self.slots[cells[$0].slot].name }) }
        movedKeys.forEach { key in
            if let giver = keys[key].key.givers.first { slots[giver, default: []].formUnion(keys[key].given.map { self.slots[$0.slot].name }) }
        }
        moved = RefSet()
        movedKeys = RefSet()
        return slots
    }

    /// What somebody waited for and is worked out.
    func takeTold() -> [Int: FormulaTold] {
        defer { told = [:] }
        return told
    }

    func answers(of shape: ShapeRef) -> ShapeAnswers {
        var answers = ShapeAnswers()
        for ref in shapes[shape].cells {
            let cell = cells[ref]
            guard !cell.formulas.isEmpty else { continue }
            let slot = slots[cell.slot]
            let isCheck = slot.isProperty && shapes[shape].says.map { rules.target(slot.name, of: $0.kind) == nil } ?? false
            let layers = cell.formulas.map { ref in
                let formula = formulas[ref], node = nodes[formula.node]
                return ShapeAnswers.Layer(source: formula.source, outcome: node.checkedAt == 0 ? nil : node.outcome)
            }
            answers.slots[slot.name] = ShapeAnswers.Slot(isTyped: cell.typed != nil, layers: layers, givesWay: slot.isProperty, isCheck: isCheck)
        }
        return answers
    }
}

// MARK: - In words

extension Outcome {
    /// The shapes it is said with the titles of.
    var named: [ShapeID] {
        switch self {
        case .value(let value): value.shapes
        case .part, .nothing, .problem: []
        case .loop(let shapes): shapes
        case .waits(let trouble): [trouble.shape]
        }
    }

    /// As the faces say it, `title` saying what a shape is called now.
    func said(_ title: (ShapeID) -> String) -> FormulaAnswer.Outcome {
        switch self {
        case .value, .part, .nothing: .value(value)
        case .problem(let problem): .problem(problem)
        case .loop(let shapes): .problem(FormulaProblem(.loop, short: "loops", message: Self.looped(shapes.map(title)), shapes: shapes))
        case .waits(let trouble):
            .problem({
                let name = title(trouble.shape)
                return FormulaProblem(.waits, short: "waits for \(name)", message: trouble.problem.map { "\(name): \($0.line)" } ?? "\(name) is in a loop.",
                                      shapes: [trouble.shape])
            }())
        }
    }

    /// `Design, Build and Test wait for each other.`
    private static func looped(_ names: [String]) -> String {
        guard names.count > 1 else { return "\(names.first ?? "It") waits for itself." }
        let most = 4
        let said = names.count > most + 1 ? Array(names.prefix(most)) + ["\(names.count - most) more"] : names
        return said.dropLast().joined(separator: ", ") + " and \(said[said.count - 1]) wait for each other."
    }
}

// MARK: - The whole file's

/// What the formulas of every shape came to when it was taken (`FormulaIndex.table`), to be read anywhere.
public struct FormulaAnswerTable: Sendable {
    let shown: [ShapeID: ShapeAnswers]

    init(shown: [ShapeID: ShapeAnswers]) { self.shown = shown }

    /// None.
    public init() { shown = [:] }

    /// What shows in each slot of a shape that a formula fills: none for a blank, a problem, and a slot a typed value stands in.
    public func values(of shape: ShapeID) -> [String: FormulaValue] {
        guard let answers = shown[shape] else { return [:] }
        return answers.slots.compactMapValues { slot in
            guard let showing = slot.showing, case .value(let value)? = slot.layers[showing].outcome, !value.isBlank else { return nil }
            return value
        }
    }
}

/// What shapes hold in their values as formulas read them, typed or worked out, as it was when it was taken: for any thread
/// (`FormulaIndex.values`).
public struct FormulaValues: Sendable {
    let rules: FormulaRules
    let table: FormulaAnswerTable

    /// What a shape shares its names with; nil for one no formula fills anything on.
    public func key(of record: AnyShapeRecord) -> FormulaNamesKey? { rules.naming?.key(record) }

    /// Each value the shape holds something in, by its key: what is typed, in the order its rows have, then what formulas came to.
    public func held(by record: AnyShapeRecord) -> [(key: String, value: FormulaValue)] {
        let typed = (rules.naming?.typedKeys(record) ?? []).compactMap { key in
            rules.naming?.typed(record, key).map { (key: key, value: FormulaValue($0)) }
        }.filter { !$0.value.isBlank }
        let worked = table.values(of: record.id).filter { key, _ in !key.hasPrefix("$") && !typed.contains { $0.key == key } }
        return typed + worked.sorted { $0.key < $1.key }.map { (key: $0.key, value: $0.value) }
    }
}

extension FormulaValue {
    /// The shapes in it: what it is said with the titles of.
    fileprivate var shapes: [ShapeID] {
        switch self {
        case .shape(let id): [id]
        case .list(let items): items.flatMap(\.shapes)
        case .group(let members): members.values.flatMap(\.shapes)
        case .blank, .number, .text, .yes, .day: []
        }
    }
}
