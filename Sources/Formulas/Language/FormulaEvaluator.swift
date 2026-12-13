import Canvas

// Working a formula out: over a world, for a shape or for none, to an answer or to the formula's own problem. It keeps nothing
// between runs and has no effects: stopped by `notReady` at any read, it is run again from the start.

/// What a formula came to, and, where it was asked to, what it read to come to it.
public struct FormulaEvaluation: Sendable {
    public let outcome: FormulaAnswer.Outcome
    public let working: FormulaWorking?
    /// For an answer that is nothing, the row it found nothing in (`FormulaAnswer.emptyRow`).
    public let emptyRow: String?
    /// The names it asked of things that have none of them, which a part is kept with (`FormulaPartAnswer`).
    public let lacks: [FormulaLack]

    public init(outcome: FormulaAnswer.Outcome, working: FormulaWorking? = nil, emptyRow: String? = nil, lacks: [FormulaLack] = []) {
        self.outcome = outcome
        self.working = working
        self.emptyRow = emptyRow
        self.lacks = lacks
    }

    /// Nil for a problem; `.blank` for an answer that is nothing.
    public var value: FormulaValue? {
        if case .value(let value) = outcome { value } else { nil }
    }

    public var problem: FormulaProblem? {
        if case .problem(let problem) = outcome { problem } else { nil }
    }
}

public struct FormulaEvaluator: Sendable {
    public let functions: FormulaFunctionTable

    public init(functions: FormulaFunctionTable = .standard) {
        self.functions = functions
    }

    /// Works a formula out for a shape, or for none: a formula that begins at a query of its own (`avg({:is-a("Order")}.total)`)
    /// needs none, and one that reads a name of a shape says so. One that doesn't read is its problem.
    ///
    /// - Parameters:
    ///   - allowsSeveral: an answer of several values is a list, where otherwise it is a problem (`2 values where one fits`).
    ///   - isExplaining: notes what each part read (`FormulaEvaluation.working`), and has the world work a part that reads nothing
    ///     of the shape out where it is, not ask what it kept.
    /// - Throws: `.notReady` where the world isn't ready for a read, once it has noted what it needs. Never a problem: the
    ///   formula's own is the evaluation's.
    public func evaluate(_ formula: FormulaText, for shape: ShapeID?, in world: any FormulaWorld, allowsSeveral: Bool = false,
                         isExplaining: Bool = false) throws(FormulaHalt) -> FormulaEvaluation {
        let tree: FormulaTree
        do {
            tree = try FormulaTree(reading: formula.text)
        } catch {
            return FormulaEvaluation(outcome: .problem(error), working: nil)
        }
        return try evaluate(formula, reading: tree, for: shape, in: world, allowsSeveral: allowsSeveral, isExplaining: isExplaining)
    }

    /// The same of one whose text has been read, as `tree`.
    public func evaluate(_ formula: FormulaText, reading tree: FormulaTree, for shape: ShapeID?, in world: any FormulaWorld,
                         allowsSeveral: Bool = false, isExplaining: Bool = false) throws(FormulaHalt) -> FormulaEvaluation {
        try evaluate(tree, part: nil, bound: FormulaBinding(shapes: formula.names, order: formula.order), for: shape, in: world,
                     allowsSeveral: allowsSeveral, isExplaining: isExplaining)
    }

    /// What a part that reads nothing of the shape comes to, for no shape: the list of its values. What a world that keeps closed
    /// parts works one out with. The names are its formula's, and read in its order.
    public func evaluate(_ part: FormulaClosedPart, names: [String: ShapeID] = [:], order: FormulaText.NameOrder = .keysFirst,
                         in world: any FormulaWorld) throws(FormulaHalt) -> FormulaEvaluation {
        try evaluate(part.formula, part: part, bound: FormulaBinding(shapes: names, order: order), for: nil, in: world, allowsSeveral: true, isExplaining: false)
    }

    private func evaluate(_ tree: FormulaTree, part: FormulaClosedPart?, bound: FormulaBinding, for shape: ShapeID?, in world: any FormulaWorld,
                          allowsSeveral: Bool, isExplaining: Bool) throws(FormulaHalt) -> FormulaEvaluation {
        try FormulaStack.run(levels: tree.root.depth) { () throws(FormulaHalt) in
            try workedOut(tree, part: part, bound: bound, for: shape, in: world, allowsSeveral: allowsSeveral, isExplaining: isExplaining)
        }
    }

    private func workedOut(_ tree: FormulaTree, part: FormulaClosedPart?, bound: FormulaBinding, for shape: ShapeID?, in world: any FormulaWorld,
                           allowsSeveral: Bool, isExplaining: Bool) throws(FormulaHalt) -> FormulaEvaluation {
        if let slip = functions.firstSlip(in: tree) {
            return FormulaEvaluation(outcome: .problem(slip), working: nil)
        }
        let run = FormulaRun(world: world, tree: tree, part: part, bound: bound, me: shape, functions: functions, isExplaining: isExplaining)
        let outcome: FormulaAnswer.Outcome
        do {
            outcome = .value(try run.answer(of: part?.node ?? tree.root, allowsSeveral: allowsSeveral))
        } catch .problem(let problem) {
            outcome = .problem(problem)
        } catch .notReady {
            throw .notReady
        }
        return FormulaEvaluation(outcome: outcome, working: isExplaining ? run.working(outcome) : nil,
                                 emptyRow: outcome == .value(.blank) ? run.emptyRow : nil, lacks: run.lacked)
    }
}

extension FormulaRun {
    /// What the formula comes to: one value, a shape as its title, or, where several are allowed, the list.
    func answer(of node: FormulaNode, allowsSeveral: Bool) throws(FormulaHalt) -> FormulaValue {
        let frame = Frame(item: me.map { Entry(.shape($0), shape: $0) }, via: nil, isTraced: isExplaining, isWhole: true)
        let values = try work(node, [frame])[0]
        if allowsSeveral { return values.count == 1 ? values[0] : .list(values) }
        guard let value = try one(values, node) else { return .blank }
        if case .shape(let shape) = value { return try title(of: shape).map { .text($0) } ?? .blank }
        return value
    }

    func working(_ outcome: FormulaAnswer.Outcome) -> FormulaWorking {
        func item(_ entry: Entry) -> FormulaWorking.Item { FormulaWorking.Item(value: entry.value, shape: entry.shape, via: entry.via) }
        let reads = readOrder.compactMap { range -> FormulaWorking.Read? in
            guard let read = self.reads[range] else { return nil }
            return FormulaWorking.Read(
                range: range, name: read.name, steps: read.steps,
                items: read.items.map(item),
                turnedAway: read.turnedAway.map { FormulaWorking.TurnedAway(item: item($0.entry), test: $0.test) },
                without: read.withoutValue, arrows: read.arrows)
        }
        return FormulaWorking(reads: reads, outcome: outcome)
    }
}

extension FormulaFunctionTable {
    /// The first call in a formula that is no function, or is given what it can't take: the formula's own slip.
    func firstSlip(in tree: FormulaTree) -> FormulaProblem? {
        func check(_ node: FormulaNode) -> FormulaProblem? {
            for part in node.content.parts { if let slip = check(part) { return slip } }
            guard case .call(let call) = node.content else { return nil }
            guard let function = function(named: call.name) else {
                return unknown(call.name, written: String(Array(tree.text)[call.nameRange]), range: call.nameRange)
            }
            if call.arguments.count < function.least || call.arguments.count > (function.most ?? .max) {
                return FormulaProblem(.slip, short: "doesn’t read", message: function.arityMessage, range: node.range)
            }
            return nil
        }
        return check(tree.root)
    }
}
