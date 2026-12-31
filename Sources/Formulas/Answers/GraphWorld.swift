import Canvas
import Queries
import Topology

// The world the kept formulas are worked out over: the graph itself, for the formula it has in hand. All it answers it notes as
// read by that formula. What isn't up to date is noted too, and the rest of the step answered, so a formula that sums a thousand
// values asks once for all those that are to be worked out first, and is worked out again once they are.

extension FormulaGraph {
    /// What a node came to, noted as read: blank for one that is open, since it waits for this one; nil for one that has to be
    /// brought up to date first.
    func take(_ node: NodeRef) -> Outcome? {
        note(node)
        if nodes[node].mark == .settled { return nodes[node].outcome }
        if nodes[node].isOpen {
            reading.leadsTo = min(reading.leadsTo, nodes[node].met)
            return .blank
        }
        reading.needs.append(node)
        return nil
    }

    /// Notes a node as read by the one in hand, once.
    func note(_ node: NodeRef) {
        guard nodes[node].notedIn != lastReading else { return }
        nodes[node].notedIn = lastReading
        reading.reads.append(node)
    }

    /// Ends a step that came by something not up to date, or that the run has to stop for.
    private func endStep() throws(FormulaHalt) {
        if pause != nil || !reading.needs.isEmpty { throw .notReady }
    }

    /// What the formula takes a value's outcome for, its trouble noted: the first a formula comes by is what it waits for.
    private func value(of outcome: Outcome, on shape: ShapeID) -> FormulaValue {
        if reading.trouble == nil { reading.trouble = outcome.trouble(of: shape) }
        return outcome.value
    }

    /// The row of a shape, read if it wasn't; nil where its givers' names have to be asked for first.
    private func readShape(_ id: ShapeID) -> ShapeRef? {
        let ref = shape(id)
        if shapes[ref].isRead || read(ref) { return ref }
        pause = .question
        return nil
    }

    // MARK: Working a formula out

    /// What a formula comes to on its shape, or a part of formulas for the one it reads or for none; nil where something it reads has to be brought up to
    /// date first.
    func workOut(_ formula: FormulaRef) -> Outcome? {
        let known = formulas[formula], text = texts[known.text]
        let shape = known.cell.map { cells[$0].shape }
        var problem: FormulaProblem?
        var value = FormulaValue.blank, emptyRow: String?, lacks: [FormulaLack] = []
        switch text.tree {
        case .failure(let slip): problem = slip
        case .success(let tree):
            // What is wrong with it for every shape is wrong on each, also where it finds nothing to go wrong on.
            if let shape {
                note(subjectNode(shape))
                if let key = shapes[shape].says?.key {
                    guard let check = take(checkNode(known.text, for: key)) else { return nil }
                    if case .problem(let slip) = check { problem = slip }
                }
            }
            if problem == nil {
                do throws(FormulaHalt) {
                    let several = shape == nil || known.cell.map(holdsSeveral) == true
                    let evaluation = try evaluator.evaluate(text.formula, reading: tree, for: (shape ?? known.asOf).map { shapes[$0].id }, in: self,
                                                            allowsSeveral: several)
                    value = evaluation.value ?? .blank
                    emptyRow = evaluation.emptyRow
                    lacks = evaluation.lacks
                    problem = evaluation.problem ?? known.cell.flatMap { self.problem(with: value, in: $0) }
                    if problem == nil, let cell = known.cell { value = canonical(value, in: cell) }
                } catch {
                    return nil
                }
                #if DEBUG
                work.formulas += 1
                #endif
            }
        }
        let outcome = outcome(value, problem, of: known.source, filling: known.cell.map { slots[cells[$0].slot].name }, emptyRow: emptyRow)
        // What one shape's formula read is no one else's to say.
        guard shape == nil, !lacks.isEmpty, case .value(let value) = outcome else { return outcome }
        return .part(FormulaPartAnswer(value, lacks: lacks))
    }

    /// What a formula came to, as what reads it takes it.
    func outcome(_ value: FormulaValue, _ problem: FormulaProblem?, of source: FormulaSource, filling slot: String?, emptyRow: String?) -> Outcome {
        // What it read that has trouble of its own comes first: the rest may be well once that is.
        if let trouble = reading.trouble { return .waits(trouble) }
        guard let problem else { return value.isBlank ? emptyRow.map(Outcome.nothing) ?? .blank : .value(value) }
        // A slip is the formula's: said once, at the type that has it, which every shape of the type waits for.
        if case .giver(let giver) = source, let slot, problem.kind == .slip || problem.kind == .unfinished {
            return .waits(Trouble(shape: giver, slot: slot, problem: problem))
        }
        return .problem(problem)
    }

    /// What is wrong with a formula for the shapes of a key, before any is asked; nil where something that reads has to be brought
    /// up to date first.
    func workOut(_ check: CheckRef) -> Outcome? {
        let known = checks[check].key, text = texts[known.text]
        guard case .success(let tree) = text.tree else { return text.tree.slip.map(Outcome.problem) ?? .blank }
        do throws(FormulaHalt) {
            return try slip(in: text.formula, reading: tree, for: known.key).map(Outcome.problem) ?? .blank
        } catch {
            return nil
        }
    }

    func slip(in formula: FormulaText, reading tree: FormulaTree, for key: KeyRef) throws(FormulaHalt) -> FormulaProblem? {
        if let slip = try rules.checker.problem(in: formula, reading: tree, for: keys[key].key, in: self) { return slip }
        // A query that can't be asked of any shape can't be of one.
        for use in tree.queries {
            let list = self.list(.query(query(use.text, names: formula.names, hasScope: true)), nil)
            note(lists[list].node)
            guard lists[list].isAsked || ask(list) else { throw .notReady }
            if let problem = lists[list].problem { return problem.placed(in: use, of: tree) }
        }
        return nil
    }

    /// What is wrong with an answer as what fills a cell's slot; nil for nothing.
    private func problem(with answer: FormulaValue, in cell: CellRef) -> FormulaProblem? {
        problem(with: answer, filling: cells[cell].slot, on: cells[cell].shape)
    }

    /// Whether several things may be what fills a cell: a property may say so.
    private func holdsSeveral(_ cell: CellRef) -> Bool {
        holdsSeveral(slots[cells[cell].slot].name, on: cells[cell].shape)
    }

    /// The same of a slot of a shape, by name.
    func holdsSeveral(_ slot: String, on shape: ShapeRef) -> Bool {
        rules.holdsSeveral(slot, of: shapes[shape].says?.kind)
    }

    /// An answer as the property its cell fills holds it; as it is for a value people name.
    private func canonical(_ answer: FormulaValue, in cell: CellRef) -> FormulaValue {
        let slot = slots[cells[cell].slot]
        guard slot.isProperty, !answer.isBlank, let says = shapes[cells[cell].shape].says else { return answer }
        return rules.target(slot.name, of: says.kind)?.canonical(answer, in: file.reader.file) ?? answer
    }

    func problem(with answer: FormulaValue, filling slot: SlotRef, on shape: ShapeRef) -> FormulaProblem? {
        guard !answer.isBlank, let says = shapes[shape].says, let key = says.key else { return nil }
        let slot = slots[slot]
        if slot.isProperty {
            if let target = rules.target(slot.name, of: says.kind) { return target.problem(with: answer, in: file.reader.file) }
            return keys[key].names?.checks.first { $0.slot == slot.name }?.problem(with: answer)
        }
        guard let value = keys[key].names?.values.first(where: { $0.key == slot.name }) else { return nil }
        return value.kind.problem(answer: answer, label: value.label)
    }
}

extension FormulaGraph: FormulaWorld {
    var today: FormulaDay {
        note(todayNodeNow())
        return file.today
    }

    func subjects(_ ids: [ShapeID]) throws(FormulaHalt) -> [FormulaSubject?] {
        var subjects: [FormulaSubject?] = []
        subjects.reserveCapacity(ids.count)
        try spend(Cost.read * ids.count)
        for id in ids {
            guard let shape = readShape(id) else { continue }
            note(subjectNode(shape))
            guard let says = shapes[shape].says, let names = says.key.flatMap({ keys[$0].names }) else {
                subjects.append(nil)
                continue
            }
            subjects.append(FormulaSubject(names: names, own: says.own, isArrow: !rules.hasBox(says.kind), isOpenPlace: rules.isOpenPlace(says.kind)))
        }
        try endStep()
        return subjects
    }

    func names(for key: FormulaNamesKey) throws(FormulaHalt) -> FormulaNames {
        let ref = self.key(key)
        note(namesNode(ref))
        guard let names = names(ref) else {
            pause = .question
            throw .notReady
        }
        return names
    }

    func values(in slot: String, of ids: [ShapeID]) throws(FormulaHalt) -> [FormulaValue] {
        try spend(Cost.read * ids.count)
        let slot = self.slot(slot)
        var values: [FormulaValue] = []
        values.reserveCapacity(ids.count)
        for id in ids {
            guard let shape = readShape(id), let outcome = take(cells[cell(shape, slot)].node) else { continue }
            values.append(value(of: outcome, on: id))
        }
        try endStep()
        return values
    }

    func items(_ list: FormulaList, of ids: [ShapeID]) throws(FormulaHalt) -> [[FormulaItem]] {
        let kind: KnownList.Kind = switch list {
        case .row(let row): .row(self.row(row))
        case .inside: .inside
        case .parent: .parent
        case .incoming: .incoming
        case .outgoing: .outgoing
        case .from: .from
        case .to: .to
        }
        var items: [[FormulaItem]] = []
        items.reserveCapacity(ids.count)
        // One that waits for the main actor keeps none of the others waiting for their turn.
        var isWaiting = false
        for id in ids {
            let list = self.list(kind, shape(id))
            note(lists[list].node)
            if lists[list].isAsked || ask(list) {
                if !isWaiting { items.append(try itemsOrProblem(list)) }
            } else if pause == .question {
                isWaiting = true
            } else {
                throw .notReady
            }
        }
        if isWaiting { throw .notReady }
        return items
    }

    func found(by query: String, names: [String: ShapeID], for shape: ShapeID?) throws(FormulaHalt) -> [ShapeID] {
        let ref = self.query(query, names: names, hasScope: shape != nil)
        let list = self.list(.query(ref), queries[ref].key.hasScope && isAskable(ref) ? shape.map { self.shape($0) } : nil)
        note(lists[list].node)
        guard lists[list].isAsked || ask(list) else { throw .notReady }
        if let problem = lists[list].problem { throw .problem(problem) }
        waitForUnanswered(in: list)
        return lists[list].found
    }

    private func itemsOrProblem(_ list: ListRef) throws(FormulaHalt) -> [FormulaItem] {
        if let problem = lists[list].problem { throw .problem(problem) }
        waitForUnanswered(in: list)
        return lists[list].items
    }

    /// What goes by a list that passed a shape over, nobody having said what it went by there, waits for that shape.
    private func waitForUnanswered(in list: ListRef) {
        if reading.trouble == nil { reading.trouble = lists[list].unanswered }
    }

    /// Stops a step there is no time for.
    private func spend(_ time: Int) throws(FormulaHalt) {
        guard limit.allows(time) else {
            pause = .time
            throw .notReady
        }
    }

    func titles(of ids: [ShapeID]) throws(FormulaHalt) -> [String?] {
        try spend(Cost.read * ids.count)
        let nodes = ids.map { titleNode(shape($0)) }
        for node in nodes { note(node) }
        guard settle(titles: nodes.filter { self.nodes[$0].mark != .settled }) else { throw .notReady }
        return nodes.map { node in if case .value(.text(let title)) = self.nodes[node].outcome { title } else { nil } }
    }

    // What only words a problem is said to somebody who looks, and is in nothing kept: a kept answer would not move with it.

    func glance(at slot: String, of shape: ShapeID) -> FormulaValue {
        guard isExplaining, let shape = known(shape) else { return .blank }
        if let slot = slotRefs[slot], let cell = existingCell(shape, slot) { return nodes[cells[cell].node].outcome.value }
        // One that only holds what is typed has a cell once a formula has read it.
        guard let record = file.topology.shape(shapes[shape].id) else { return .blank }
        if let typed = typed(on: record, slot, kind: .any) { return typed }
        if case .value(let said)? = rules.live.answer(slot, of: record, file.reader.live(of: record.id)) { return said }
        return .blank
    }

    func numberNames() -> [String] {
        guard isExplaining else { return [] }
        var counts: [String: Int] = [:]
        for index in 0 ..< keys.count {
            let known = keys[Ref(index)]
            for value in known.names?.values ?? [] where value.kind == .number { counts[value.label, default: 0] += known.shapes.count }
        }
        return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
    }

    func isValueSomewhere(_ name: String) throws(FormulaHalt) -> Bool { try !everybodys(name, isRow: false).kinds.isEmpty }

    func kinds(called name: String) throws(FormulaHalt) -> [FormulaKind] { try everybodys(name, isRow: false).kinds }

    func isRowSomewhere(_ name: String) throws(FormulaHalt) -> Bool { nodes[try everybodys(name, isRow: true).node].outcome == .value(.yes(true)) }

    func closedAnswer(of part: FormulaClosedPart, names: [String: ShapeID]) throws(FormulaHalt) -> FormulaPartAnswer? {
        let node = partNode(text(FormulaText(part.text, names: self.names(names, in: part.text))))
        // The part itself, being worked out for all the formulas that have it.
        if node == steps.last?.node { return nil }
        guard let outcome = take(node) else { throw .notReady }
        switch outcome {
        case .value(let value): return FormulaPartAnswer(value)
        case .part(let answer): return answer
        case .nothing: break
        // Its place is the part's in this formula.
        case .problem(let problem): throw .problem(problem.placed(at: part.range))
        case .waits(let trouble):
            if reading.trouble == nil { reading.trouble = trouble }
        // Never a part's: what it reads goes round, and it waits for that.
        case .loop: break
        }
        return FormulaPartAnswer(.blank)
    }

    func sharedAnswer(of part: FormulaSharedPart, names: [String: ShapeID], on shape: ShapeID) throws(FormulaHalt) -> FormulaPartAnswer? {
        guard let outcome = take(partNode(text(FormulaText(part.text, names: self.names(names, in: part.text))), of: self.shape(shape))) else { throw .notReady }
        switch outcome {
        case .value(let value): return FormulaPartAnswer(value)
        case .part(let answer): return answer
        // What is wrong is said of where it stands in each formula that has it.
        case .problem: return nil
        case .waits(let trouble): if reading.trouble == nil { reading.trouble = trouble }
        case .nothing, .loop: break
        }
        return FormulaPartAnswer(.blank)
    }
}

extension Result where Failure == FormulaProblem {
    /// What is wrong with a text that doesn't read.
    fileprivate var slip: FormulaProblem? { if case .failure(let slip) = self { slip } else { nil } }
}
