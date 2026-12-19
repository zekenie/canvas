import AppKit
import Canvas
import Formulas
import FormulaWords
import Types

// What picking a row does, what lighting one does, and the words handed to the model. A row picked changes the text of the field as typed
// text is changed, so the board follows and what is wrong with it is said as it would be. A row lit is tried on the board: the formula it
// stands for is written as the field's own, and put back as the light moves on or the list shuts (`tried`, the one way a list has).

extension InPlaceWriting {
    // MARK: Picking

    func apply(_ take: Suggestion.Take, in session: WritingSession) {
        putBack(session)
        switch take {
        case .mend(let range, let text): mend(range, with: text, in: session)
        case .formula(let formula, let name, let words): put(formula, name: name, words: words, in: session)
        case .ask(let words): ask(words, in: session)
        }
    }

    /// A whole formula in place of the text. Where a value is being named it brings its name, unless one was typed that is no part of how
    /// the formula was found.
    private func put(_ formula: String, name: String?, words: String, in session: WritingSession) {
        if session.role == .new {
            let typed = session.name.trimmed.lowercased()
            if let name, typed.isEmpty || session.isNameOffered || (typed.count > 2 && words.lowercased().hasPrefix(typed)), whyTaken(name, in: session) == nil {
                session.name = name
                session.isNameOffered = false
                session.view.name?.show(name)
                session.taken = nil
            }
            if !session.isFormula { makeFormula(session) }
            focusValue(in: session)
        }
        session.lit = nil
        session.view.entry.show(formula)
        textChanged(in: session)
    }

    // MARK: Lighting

    /// The name of a formula lit stands in the line while it is, where nobody has typed one: what picking it would call the value.
    func lend(_ name: String, in session: WritingSession) {
        guard session.role == .new, session.name.trimmed.isEmpty || session.isNameOffered, whyTaken(name, in: session) == nil else { return }
        session.lent = WritingSession.Lent(name: session.name, isOffered: session.isNameOffered)
        session.name = name
        session.isNameOffered = true
        session.view.name?.show(name, selectingAll: session.isInName)
    }

    /// The name the line had stands in it again.
    func takeBackName(_ session: WritingSession) {
        guard let lent = session.lent else { return }
        session.lent = nil
        (session.name, session.isNameOffered) = (lent.name, lent.isOffered)
        session.view.name?.show(lent.name, selectingAll: session.isInName)
    }

    /// The formula written as the field's own, for the board to show what it comes to; what it returns puts back what was there. A
    /// value or a formula typed over is the shape's own, and a type's formula is the type's.
    func tryOnBoard(_ formula: String, in session: WritingSession) -> @MainActor () -> Void {
        tried({
            if let giver = session.giver {
                definer?.writeFormula(formula, ofField: session.slot, in: giver, isDone: false, before: session.fieldBefore,
                                      joining: editor.card?.id == AnyHashable(session.card) ? session.card : nil)
            } else {
                writer?.writeOwnFormula(formula, ofValue: session.slot, on: session.shape, isDone: false, before: session.before, step: step(of: session))
            }
        }, ringing: [], in: session)
    }

    // MARK: The words

    /// The slot the model is told the formula fills.
    private func slot(askedOf session: WritingSession) -> String {
        guard session.role == .new else { return session.slot }
        let name = session.name.trimmed
        return name.isEmpty ? "" : property(named: name, in: session) ?? SchemaFields.key(forName: name) ?? ""
    }

    /// Hands words to the model for a formula: the line reads `Interpreting…` and the board keeps what it had; what comes back is the
    /// field's text, tried as typed text is. A failure is said in the line, in the words the app has for it, with what was typed kept.
    func ask(_ words: String, in session: WritingSession) {
        guard let model = editor.formulaWords, model.isAvailable, let key = names(for: session) else { return }
        beginSuggesting(session)
        session.words?.cancel()
        session.askFailure = nil
        session.isListShut = false
        let slot = slot(askedOf: session), sample = session.sample
        session.words = waiting(for: session) { () -> Result<String, FormulaWordsProblem> in
            do throws(FormulaWordsProblem) { return .success(try await model.ask(words, for: key, filling: slot, on: sample)) } catch { return .failure(error) }
        } then: { field, session, answer in
            session.words = nil
            switch answer {
            case .success(let text):
                session.view.entry.show(text)
                field.textChanged(in: session)
            case .failure(let problem):
                session.askFailure = problem.words
                field.refresh(session)
            }
        }
        refresh(session)
    }

    /// Takes the question back: Escape while words are out.
    func takeBackQuestion(in session: WritingSession) {
        session.words?.cancel()
        session.words = nil
        session.askFailure = nil
        refresh(session)
    }

    /// Return on words that read as no formula: the one formula in words that fits them as they are typed, else the model. One that only
    /// comes near them is listed, to be picked, and never taken for what was meant.
    func askOrTake(in session: WritingSession) {
        let near = Set(session.ideas.filter { !WholeFormulas.fits($0, session.text) }.map(\.formula))
        let formulas = session.listed.indices.filter { index in session.listed[index].formula.map { !near.contains($0) } == true && session.listed[index].pick != nil }
        if formulas.count == 1, let pick = session.listed[formulas[0]].pick { return pick() }
        ask(session.text.trimmed, in: session)
    }
}
