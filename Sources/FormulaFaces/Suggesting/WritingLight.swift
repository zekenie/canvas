import Canvas
import Formulas
import Foundation
import Types

// The light while a formula is written: what the formula in the field reads on the shape it is tried on is lit as if its answer were
// rested on (`FormulaLooking.tryOut`, worked out by the engine off the main actor, so no letter waits for it), the board's rest dimmed.
// With the caret in one name, only what that name reads; with a row of the list lit, what that row's formula reads. A formula that doesn't
// read yet is lit by the last text that did. Emptied, the answers it leaves stand faint. Gone when the field is.

extension InPlaceWriting {
    func lightWritten(_ session: WritingSession) {
        guard let faces = editor.formulaFaces else { return }
        guard !session.isEnding, session.role == .cell || session.role == .new else { return faces.tryOut(nil) }
        // A row of the list that is lit lights what its formula reads, though what is typed is none yet (a line that adds a value).
        let tried = session.lit.flatMap { session.listed.indices.contains($0) ? session.listed[$0].formula : nil }
        guard session.isFormula || tried != nil else { return faces.tryOut(nil) }
        beginSuggesting(session)
        guard let sample = session.sample else { return faces.tryOut(nil) }
        var formula: String?, only: Range<Int>?
        if let tried {
            formula = tried
        } else if !session.isEmpty {
            if session.problem == nil {
                session.lastGood = session.text
                formula = session.text
                only = nameAtCaret(of: session)
            } else if let key = names(for: session), case let closed = SuggestionReading.closed(session.text), closed != session.text,
                      index?.problem(with: FormulaText(closed, order: .labelsFirst), for: key) == nil {
                // What is left open is closed, as a spreadsheet closes it: it is lit as it will read.
                session.lastGood = closed
                formula = closed
            } else if !session.lastGood.isEmpty {
                formula = session.lastGood
            }
        }
        let faint = formula == nil && session.isEmpty ? keptAnswers(of: session) : []
        faces.tryOut(FormulaTrial(FormulaCell(sample, lightSlot(of: session)), formula: formula.map { FormulaText($0, order: .labelsFirst) }, only: only,
                                  giver: session.giver, faint: faint))
    }

    /// The one name the caret is in, where the formula reads more than one.
    private func nameAtCaret(of session: WritingSession) -> Range<Int>? {
        guard let tree = try? FormulaTree(reading: session.text) else { return nil }
        let names = tree.references.map(\.range), caret = session.view.entry.caret
        return names.count > 1 ? names.first { caret > $0.lowerBound && caret < $0.upperBound } : nil
    }

    /// The answers a formula emptied leaves, where it had them: the shape's own, or those of the shapes of its type.
    private func keptAnswers(of session: WritingSession) -> [FormulaCell] {
        guard session.role == .cell, session.before.formula?.formula != nil || session.fieldBefore?.kept.formula != nil else { return [] }
        guard let giver = session.giver else { return [FormulaCell(session.shape, session.slot)] }
        let filled = index?.shapes(filledBy: giver, session.slot) ?? []
        return (session.facts?.shapes ?? []).filter(filled.contains).prefix(FacesStyle.deeperWorkings).map { FormulaCell($0, session.slot) }
    }
}
