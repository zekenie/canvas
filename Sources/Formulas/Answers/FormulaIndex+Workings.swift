import Canvas
import Topology

// What formulas come to for whoever asks, and what each part of them read: one that fills a slot, as a person reads it
// (`formula(of:_:from:)`), one that is being written, or one that stands nowhere. None of it is kept.

/// A formula somebody asks about.
public struct FormulaAsk: Sendable {
    public let formula: FormulaText
    /// The slot it fills, which what it comes to has to fit; nil for a formula that fills none.
    public let slot: String?
    /// The shape it is worked out for; nil for none, where it begins at a query of its own.
    public let shape: ShapeID?
    /// Whether several values are a list and a shape is itself, where a slot holds one value, and a shape's title for a shape.
    public let allowsSeveral: Bool
    /// Whether what each part of it read is told. It is then all read again for each shape; untold, what reads nothing of the shape
    /// is worked out once for all who ask at once.
    public let isExplained: Bool

    public init(_ formula: FormulaText, filling slot: String? = nil, on shape: ShapeID?, allowsSeveral: Bool = false, isExplained: Bool = true) {
        self.formula = formula
        self.slot = slot
        self.shape = shape
        self.allowsSeveral = allowsSeveral
        self.isExplained = isExplained
    }
}

extension FormulaIndex {
    /// What a formula comes to in a slot of a shape, with what each part of it read, where in this text: what resting on an answer
    /// shows, and what one being written would come to (`workings(_:)`).
    public func working(_ formula: FormulaText, filling slot: String? = nil, on shape: ShapeID?) async -> FormulaEvaluation? {
        await workings([FormulaAsk(formula, filling: slot, on: shape, allowsSeveral: shape == nil)])?.first
    }

    /// What some formulas come to, in their order, all asked at once. Each is worked out as it would be kept (`bound(_:for:)`), so it
    /// comes to what the answer does. A slip of its own is told as that, whosever formula it is, with what was meant as the shapes it
    /// reads say it where no name does. Nil once the editor has gone or the task is cancelled.
    public func workings(_ asked: [FormulaAsk]) async -> [FormulaEvaluation]? {
        guard !asked.isEmpty else { return [] }
        let keys = asked.map { $0.shape.flatMap { file?.record($0) }.flatMap(key(of:)) }
        // The shapes of a type ask the same: what is said of a formula is worked out once for each key.
        var rewritings: [Written: FormulaRewriting] = [:], slips: [Written: FormulaProblem?] = [:]
        let kept = zip(asked, keys).map { ask, key in
            let written = Written(formula: ask.formula, key: key)
            if let made = rewritings[written] { return made }
            let made = rewriting(ask.formula, for: key)
            rewritings[written] = made
            return made
        }
        guard let told = await told(of: zip(asked, kept).map { ask, kept in
            FormulaAsk(kept.formula, filling: ask.slot, on: ask.shape, allowsSeveral: ask.allowsSeveral, isExplained: ask.isExplained)
        }) else { return nil }
        let worded = told.indices.map { index -> FormulaEvaluation in
            var outcome = told[index].outcome
            if case .problem(let problem) = outcome {
                // Its own slip is worded by what it says, with what was meant.
                var own: FormulaProblem?
                if [.slip, .unfinished].contains(problem.kind), let key = keys[index] {
                    let written = Written(formula: asked[index].formula, key: key)
                    own = slips[written] ?? self.problem(with: asked[index].formula, for: key)
                    slips[written] = .some(own)
                }
                outcome = .problem(own?.hinted(by: problem) ?? problem.placed(at: problem.range.map(kept[index].back)))
            }
            return FormulaEvaluation(outcome: outcome, working: told[index].working, emptyRow: told[index].emptyRow)
        }
        guard asked.contains(where: \.isExplained) else { return worded }
        return await Self.placed(worded, as: kept, written: asked.map(\.formula))
    }

    /// A formula, and the key of the shape it is written for.
    private struct Written: Hashable {
        let formula: FormulaText
        let key: FormulaNamesKey?
    }

    /// The same with their workings told by the texts the formulas were written in. What a formula read may be the whole file.
    @concurrent
    private nonisolated static func placed(_ evaluations: [FormulaEvaluation], as kept: [FormulaRewriting], written: [FormulaText]) async -> [FormulaEvaluation] {
        var trees: [String: FormulaTree] = [:]
        return evaluations.indices.map { index in
            let evaluation = evaluations[index], text = written[index].text
            guard let working = evaluation.working else { return evaluation }
            if trees[text] == nil { trees[text] = try? FormulaTree(reading: text) }
            return FormulaEvaluation(outcome: evaluation.outcome, working: trees[text].map { working.back(by: kept[index], in: $0, coming: evaluation.outcome) },
                                     emptyRow: evaluation.emptyRow)
        }
    }

    // MARK: Asking the graph

    /// What the graph says of some formulas, in their order.
    private func told(of asked: [FormulaAsk]) async -> [FormulaEvaluation]? {
        guard editor != nil else { return nil }
        let ids = asked.map { ask in
            lastAsk += 1
            return FormulaGraph.Asked(id: lastAsk, ask: ask)
        }
        if answersAtOnce {
            return atOnce { graph in
                if graph.told.isEmpty, graph.asks.isEmpty { graph.asks = ids }
                return graph.runAsked(.none)
            } then: { graph in
                let told = graph.takeTold()
                return Self.all(ids.map { told[$0.id].map(said) })
            } ?? nil
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else { return continuation.resume(returning: nil) }
                let asker = FormulaAsker(of: ids.count, continuation)
                for (place, ask) in ids.enumerated() { waiting[ask.id] = (asker, place) }
                asks += ids
                goOnceSettled()
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.letGo(ids.map(\.id)) }
        }
    }

    private static func all(_ answers: [FormulaEvaluation?]) -> [FormulaEvaluation]? {
        let all = answers.compactMap { $0 }
        return all.count == answers.count ? all : nil
    }

    /// Nobody waits for these any more: a run that has them stops, and goes on without.
    private func letGo(_ ids: [Int]) {
        let gone = Set(ids)
        for id in ids { waiting.removeValue(forKey: id)?.asker.giveUp() }
        asks.removeAll { gone.contains($0.id) }
        if let graph { graph.asks.removeAll { gone.contains($0.id) } } else { away?.cancel() }
    }

    /// Takes from the graph what nobody waits for.
    func dropForgotten(of graph: FormulaGraph) {
        graph.asks.removeAll { waiting[$0.id] == nil }
    }

    /// Tells whoever still waits that nothing will come.
    func tellNobodyLeft() {
        for (_, waiting) in waiting { waiting.asker.giveUp() }
        waiting = [:]
    }

    /// Tells those who asked what the formulas came to.
    func tell(_ told: [Int: FormulaTold]) {
        for (id, answer) in told {
            if let (asker, place) = waiting.removeValue(forKey: id) { asker.take(said(answer), at: place) }
        }
    }

    private func said(_ told: FormulaTold) -> FormulaEvaluation {
        FormulaEvaluation(outcome: told.outcome.said(title), working: told.working, emptyRow: told.outcome.emptyRow)
    }
}

/// Whoever waits for what some formulas come to: told once they all are.
@MainActor final class FormulaAsker {
    private var told: [FormulaEvaluation?]
    private var left: Int
    private var continuation: CheckedContinuation<[FormulaEvaluation]?, Never>?

    init(of count: Int, _ continuation: CheckedContinuation<[FormulaEvaluation]?, Never>) {
        told = Array(repeating: nil, count: count)
        left = count
        self.continuation = continuation
    }

    /// Each place is told once.
    func take(_ evaluation: FormulaEvaluation, at place: Int) {
        told[place] = evaluation
        left -= 1
        guard left == 0 else { return }
        continuation?.resume(returning: told.compactMap { $0 })
        continuation = nil
    }

    func giveUp() {
        continuation?.resume(returning: nil)
        continuation = nil
    }
}
