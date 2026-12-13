import Canvas
import Colors
import Formulas
import Foundation
import Palette
import Types

// What the formulas and names of a list come to on the shape they are tried on, as it says them at the right of each row. Asked of the
// engine all at once and off the main actor; a row has no answer until it lands, and the list is shown again as it does.

/// A formula to be worked out for a row.
struct SuggestionAsk: Hashable {
    var text: String
    /// What a name reads, several of them: the first two are said. Else what it comes to.
    var isItems = false
    /// The slot it fills, which what it comes to has to fit and may not wait for; a color is drawn as its dot. Nil for none.
    var fills: String?

    var key: String { (isItems ? "~" : "=") + (fills ?? "") + "\n" + text }
}

/// What one asked-for formula came to, as a row says it.
enum SuggestedAnswer: Equatable {
    case shown(String)
    case color(String)
    case blank
    case problem(FormulaProblem.Kind, String)

    /// A slip: a row that says it is no formula to offer.
    var isSlip: Bool {
        if case .problem(let kind, _) = self { return kind == .slip || kind == .unfinished || kind == .unfit || kind == .loop }
        return false
    }

    /// What the answer says in words, for the field's right and for VoiceOver.
    var words: String {
        switch self {
        case .shown(let text): text
        case .color(let name): name
        case .blank: "–"
        case .problem(_, let short): short
        }
    }
}

extension InPlaceWriting {
    /// What each of these comes to, asked for those that were not asked yet; the list is made again once they have landed.
    func answers(of asks: [SuggestionAsk], for session: WritingSession) {
        guard let index, let sample = session.sample else { return }
        var seen = Set<String>(), missing: [SuggestionAsk] = []
        for ask in asks where !session.asked.contains(ask.key) && seen.insert(ask.key).inserted { missing.append(ask) }
        guard !missing.isEmpty else { return }
        session.asked.formUnion(missing.map(\.key))
        answering(session) { @MainActor [weak self, weak session] in
            let told = await index.workings(missing.map {
                FormulaAsk(FormulaText($0.text, order: .labelsFirst), filling: $0.fills, on: sample, allowsSeveral: $0.isItems, isExplained: false)
            })
            // Asked of another shape than the list is of now.
            guard let self, let session, let told, self.session === session, !session.isEnding, session.sample == sample else { return }
            for (ask, evaluation) in zip(missing, told) { session.answers[ask.key] = said(evaluation, for: ask) }
        }
    }

    /// What a query in braces finds, as the engine says; none while it is asked.
    func found(by query: String, in session: WritingSession) -> [ShapeID] {
        guard let index, let sample = session.sample, session.asked.insert("{" + query).inserted else { return session.found[query] ?? [] }
        answering(session) { @MainActor [weak self, weak session] in
            let told = await index.workings([FormulaAsk(FormulaText("count({\(query)})", order: .labelsFirst), on: sample)])
            guard let self, let session, let told, self.session === session, !session.isEnding, session.sample == sample else { return }
            session.found[query] = told.first?.working?.reads.first?.items.compactMap(\.shape) ?? []
        }
        return session.found[query] ?? []
    }

    /// Asks the engine something for the list, which is made again once that has landed.
    private func answering(_ session: WritingSession, _ ask: @escaping @MainActor () async -> Void) {
        session.answering += 1
        Task { @MainActor [weak self, weak session] in
            await ask()
            guard let self, let session else { return }
            session.answering -= 1
            if self.session === session, !session.isEnding { refresh(session) }
        }
    }

    private func said(_ evaluation: FormulaEvaluation, for ask: SuggestionAsk) -> SuggestedAnswer {
        let today = index?.today()
        switch evaluation.outcome {
        case .problem(let problem): return .problem(problem.kind, ask.isItems ? "" : problem.short)
        case .value(let value):
            if ask.isItems {
                let items: [FormulaValue] = if case .list(let all) = value { all } else if value.isBlank { [] } else { [value] }
                guard !items.isEmpty else { return .shown("none") }
                let shown = items.prefix(2).map { $0.shown(today: today, title: { [weak self] in self?.title(of: $0) }) }
                return .shown(shown.joined(separator: ", ") + (items.count > 2 ? "…" : ""))
            }
            if ask.fills == FormulaNames.colorSlot, case .text(let name) = value, editor.colors?.named(name) != nil { return .color(name) }
            return value.isBlank ? .blank : .shown(value.shown(today: today, title: { [weak self] in self?.title(of: $0) }))
        }
    }

    /// The dot a color answer is drawn as, in the dark list.
    func dot(of answer: SuggestedAnswer) -> WritingDot? {
        guard case .color(let name) = answer, let swatch = editor.colors?.named(name)?.swatch else { return nil }
        return WritingDot(name: name, color: swatch.solid.dark)
    }
}
