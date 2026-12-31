import Canvas

// How an answer was come to: a formula worked out once more over the graph, for whoever rests on its answer or is writing it. It
// reads what every other formula reads, and nothing of it is kept.

/// What it came to.
struct FormulaTold: Sendable {
    let outcome: Outcome
    let working: FormulaWorking?
}

extension FormulaGraph {
    /// What somebody asks, and by what it is told.
    struct Asked: Sendable {
        let id: Int
        let ask: FormulaAsk
    }

    /// Works out what somebody waits for. False where the run has to stop, which something newer makes it between any two of them;
    /// what waits for the main actor is left for the next run.
    func tellAsked() -> Bool {
        var waiting: [Asked] = [], next = 0
        defer { asks = waiting + asks[next...] }
        while next < asks.count {
            guard next == 0 || !limit.hasStopped() else {
                pause = .stopped
                return false
            }
            let ask = asks[next]
            next += 1
            if let answer = explain(ask.ask) {
                told[ask.id] = answer
            } else {
                waiting.append(ask)
                guard pause == .question else { return false }
                pause = nil
            }
        }
        return true
    }

    /// What a formula comes to, with what it read; nil where the run has to stop.
    private func explain(_ ask: FormulaAsk) -> FormulaTold? {
        var shape: ShapeRef?
        if let id = ask.shape {
            let ref = self.shape(id)
            guard shapes[ref].isRead || read(ref) else {
                pause = .question
                return nil
            }
            shape = ref
        }
        let tree: FormulaTree
        do throws(FormulaProblem) { tree = try FormulaTree(reading: ask.formula.text) } catch { return FormulaTold(outcome: .problem(error), working: nil) }
        while true {
            reading = Reading()
            lastReading += 1
            do throws(FormulaHalt) {
                // Only this is said to somebody: what is brought up to date for it below is kept.
                isExplaining = true
                defer { isExplaining = false }
                let slip = try shape.flatMap { shapes[$0].says?.key }.flatMap { key throws(FormulaHalt) in try self.slip(in: ask.formula, reading: tree, for: key) }
                let several = ask.allowsSeveral || ask.slot.map { slot in shape.map { holdsSeveral(slot, on: $0) } ?? false } == true
                let evaluation = try evaluator.evaluate(ask.formula, reading: tree, for: ask.shape, in: self, allowsSeveral: several,
                                                        isExplaining: ask.isExplained)
                // What was meant by a slip is what the shapes it reads have, where the names alone can only guess.
                if let slip { return FormulaTold(outcome: .problem(slip.hinted(by: evaluation.problem)), working: nil) }
                return FormulaTold(outcome: outcome(of: evaluation, filling: ask.slot, on: shape), working: evaluation.working)
            } catch {
                guard pause == nil else { return nil }
                // What each of these reads is another reading.
                let needs = reading.needs
                for node in needs where nodes[node].mark != .settled { guard bring(node) else { return nil } }
            }
        }
    }

    /// As it would come out if the formula filled the slot: in a loop where what it read leads back there.
    private func outcome(of evaluation: FormulaEvaluation, filling slot: String?, on shape: ShapeRef?) -> Outcome {
        if let slot, let shape, let loop = loop(through: slot, of: shape, from: reading.reads) { return .loop(loop) }
        let value = evaluation.value ?? .blank
        var problem = evaluation.problem
        if problem == nil, let slot, let shape { problem = self.problem(with: value, filling: self.slot(slot), on: shape) }
        return outcome(value, problem, of: .own, filling: slot, emptyRow: evaluation.emptyRow)
    }

    /// The shapes a formula in a slot would go round by, what it reads being what it read: those whose cells are come to from that
    /// slot and lead to what it reads. Nil where it doesn't read itself.
    private func loop(through slot: String, of shape: ShapeRef, from reads: [NodeRef]) -> [ShapeID]? {
        guard let cell = existingCell(shape, self.slot(slot)) else { return nil }
        let start = cells[cell].node
        var below: Set<NodeRef> = Set(reads), next = reads
        while let node = next.popLast() { for read in nodes[node].reads where below.insert(read).inserted { next.append(read) } }
        guard below.contains(start) else { return nil }
        var round: Set<NodeRef> = [start]
        next = [start]
        while let node = next.popLast() { nodes[node].readers.forEach { if below.contains($0), round.insert($0).inserted { next.append($0) } } }
        return inFileOrder(round.compactMap { node in if case .cell(let cell) = nodes[node].role { shapes[cells[cell].shape].id } else { nil } })
    }
}
