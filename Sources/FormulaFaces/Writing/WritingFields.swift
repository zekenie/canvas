import AppKit
import Canvas
import Formulas
import TextEditing
import Types

// The next field of a type: a name, then its kind (Text, Number, Date, Yes or no, Choice, or `=` for a formula), through the type's
// definer, so every shape of the type has the row.

extension InPlaceWriting {
    /// The kinds what is typed leaves, or all of them where it is none, and `=` for a formula. Nothing for a shape's own value.
    func listKinds(_ session: WritingSession) {
        session.choices = []
        session.lit = nil
        session.view.entry.placeholder = session.isChoosing ? WritingWords.options : nil
        defer { refresh(session) }
        let text = session.text.trimmed
        guard session.giver != nil, !session.isInName, !session.isFormula, !session.isChoosing, !text.contains(",") else { return }
        let all = DefinedKind.allCases, some = all.filter { plain($0.label).hasPrefix(plain(text)) }
        if some.isEmpty { session.choices.append(WritingChoice(note: WritingWords.isNoKind(text))) } else { session.lit = 0 }
        // Where none begins so it is no kind, and all are there to pick, those it is near first (`nubmer`). None is lit: near isn't
        // meant (`enum` is near Number).
        let near = some.isEmpty ? SuggestionReading.near(text, among: all.map(\.label)).map { all[$0] } : []
        session.choices += (some.isEmpty ? near + all.filter { !near.contains($0) } : some).map { kind in
            WritingChoice(kind.label) { [weak self, weak session] in
                guard let self, let session else { return }
                choose(kind, in: session)
            }
        }
        guard text.isEmpty else { return }
        session.choices.append(WritingChoice("=", about: WritingWords.formula) { [weak self, weak session] in
            guard let self, let session else { return }
            makeFormula(session)
            listKinds(session)
        })
    }

    /// A kind picked: a choice goes on to its options, any other is the field.
    private func choose(_ kind: DefinedKind, in session: WritingSession) {
        guard kind == .choice else { return add(kind, in: session) }
        session.isChoosing = true
        session.text = ""
        session.view.entry.show("")
        listKinds(session)
    }

    private func plain(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// The kind a text says: its name, or a choice's options with commas between them; nil for one that says none.
    func kind(said text: String) -> DefinedKind? {
        if text.contains(",") { return .choice }
        return DefinedKind.allCases.first { plain($0.label) == plain(text) }
    }

    /// Adds the field to the type, in one step: of the kind picked, or the one the text says, or what its formula comes to. With a name and
    /// nothing more it is text. False for a name it can't have.
    func addField(_ session: WritingSession, to giver: ShapeID, kind picked: DefinedKind? = nil) -> Bool {
        let name = session.name.trimmed
        guard !name.isEmpty, session.taken == nil, let definer else { return false }
        let isFormula = session.isFormula && !session.isEmpty
        if isFormula, let slot = property(named: name, in: session) {
            // No field: the type says the formula beside what else it says of the property.
            var isWritten = false
            writing {
                editor.undoHistory.group(FieldName.stepName("Add", name)) { isWritten = definer.writeFormula(session.text, ofField: slot, in: giver, isDone: true) }
            }
            return isWritten
        }
        let kind = isFormula ? .text : picked ?? (session.isChoosing ? .choice : kind(said: session.text)) ?? .text
        var added: String?
        writing {
            editor.undoHistory.group(FieldName.stepName("Add", name)) {
                added = definer.addField(named: name, kind: kind, to: giver)
                guard let added else { return }
                if isFormula { definer.writeFormula(session.text, ofField: added, in: giver, isDone: true) }
                guard kind == .choice, picked == nil else { return }
                for option in session.text.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) where !option.isEmpty {
                    definer.addOption(option, to: added, in: giver)
                }
            }
        }
        return added != nil
    }
}
