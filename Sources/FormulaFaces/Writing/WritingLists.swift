import AppKit
import Canvas
import CanvasRPC
import Formulas
import TextEditing
import Types

// A value's name typed over, and the short lists that have the keys: what else the name changes on, the shapes that say something over
// a type's formula, the options of a choice. The lit row is tried on the board and ringed there, and put back as the light moves on
// or the list shuts.

extension InPlaceWriting {
    // MARK: A name

    func openName(_ opening: FormulaOpening, _ record: AnyShapeRecord) -> Bool {
        let cell = opening.cell
        guard let field = book?.all(of: record).first(where: { $0.field.name == cell.slot }), field.isOwn, let standing = standing(of: opening) else { return false }
        let session = WritingSession(role: .name, opening: opening, standing: standing, hasName: true)
        session.name = cell.slot.isEmpty ? "" : FieldName.words(of: field.field)
        session.stepName = cell.slot.isEmpty ? nil : "Rename Value"
        session.view.isNameOnly = true
        session.view.name?.show(session.name, selectingAll: true)
        wire(session)
        guard present(session, focus: session.view.name) else { return false }
        if let typed = opening.typed {
            session.view.name?.show(typed)
            nameChanged(in: session)
        } else {
            refresh(session)
        }
        return true
    }

    /// Return in a name: one that can't be had is said, and the field stays open. Where other shapes have a value of the name it had, the
    /// list of what to do with theirs follows, in the same card, so the whole of it is one step.
    func renamed(_ session: WritingSession) {
        let old = session.slot, others = old.isEmpty ? [] : editor.ownNames?.shapes(with: old).subtracting([session.shape]) ?? []
        if let why = whyNot(session) {
            session.taken = why
            session.view.name?.selectAll(nil)
            return refresh(session)
        }
        guard rename(session), !others.isEmpty else { return finish(.kept) }
        offerRename(of: old, on: byTitle(others), in: session)
    }

    private func whyNot(_ session: WritingSession) -> String? {
        let name = session.name.trimmed
        guard !name.isEmpty, let record = editor.shape(inFile: session.shape), SchemaFields.key(forName: name) != session.slot else { return nil }
        return book?.problem(withName: name, on: record, besides: session.slot)
    }

    /// Gives the value the name typed. False for one it can't have, the one it had, and none.
    func rename(_ session: WritingSession) -> Bool {
        let name = session.name.trimmed
        guard !session.isRenamed, !name.isEmpty, SchemaFields.key(forName: name) != session.slot, whyNot(session) == nil else { return false }
        var new: String?
        writing {
            new = session.slot.isEmpty ? writer?.nameValue(name, of: session.shape) : writer?.renameValue(session.slot, to: name, of: session.shape, step: step(of: session))
        }
        guard let new else { return false }
        session.isRenamed = true
        session.slot = new
        return true
    }

    private func offerRename(of old: String, on others: [ShapeID], in session: WritingSession) {
        let name = session.name.trimmed, new = session.slot
        let rename: @MainActor () -> Void = { [weak self, weak session] in
            guard let self, let session else { return }
            _ = writer?.renameValue(old, to: name, onAll: others, step: step(of: session))
        }
        session.choices = [
            WritingChoice(WritingWords.renameToo(others.map(title(of:))), pick: rename, tries: { [weak self, weak session] in
                guard let self, let session else { return {} }
                return tried(rename, ringing: others.map { FormulaCell($0, new, .name) }, in: session)
            }),
            WritingChoice(WritingWords.onlyHere) {},
        ]
        session.taken = nil
        session.view.name?.isEditable = false
        refresh(session)
        session.view.window?.makeFirstResponder(session.view.list)
        lightRow(0, in: session)
    }

    // MARK: The shapes typed over a formula

    func openOvers(_ opening: FormulaOpening, _ record: AnyShapeRecord) -> Bool {
        let cell = opening.cell
        guard record[TypeSchemaProperty.self] != nil, let index, let standing = standing(of: opening) else { return false }
        let shapes = byTitle(index.shapes(over: cell.shape, cell.slot))
        guard !shapes.isEmpty else { return false }
        let session = list(opening, standing, step: "Use Formula")
        if shapes.count > 1 { session.choices.append(useFormula(WritingWords.useForAll(shapes.map(title(of:))), for: shapes, in: session)) }
        session.choices += shapes.prefix(WritingStyle.oversListed).map { useFormula(title(of: $0), about: says(of: $0, cell.slot), for: [$0], in: session) }
        return showAlone(session, lit: 0)
    }

    /// A type's first formula over values its shapes already have: whether it answers for them too. False where no list shows.
    func offerFirstFormula(over shapes: [ShapeID], after first: WritingSession) -> Bool {
        guard let giver = first.giver else { return false }
        let opening = FormulaOpening(FormulaCell(giver, first.slot, .formula), closed: first.opening.closed)
        guard let standing = standing(of: opening) ?? standing(of: first.opening) else { return false }
        let session = list(opening, standing, step: "Use Formula")
        session.choices = [useFormula(WritingWords.useForAll(shapes.map(title(of:))), for: shapes, isRinged: false, in: session), WritingChoice(WritingWords.keep(shapes.count)) {}]
        return showAlone(session, lit: 0)
    }

    /// `50 → 48.5`: what a shape says and what the formula would say.
    private func says(of shape: ShapeID, _ slot: String) -> String {
        // A property is no value of the shape's: what it was given by hand, or its own formula's answer, over the type's.
        if !SchemaDirectives.isField(slot) {
            let now = writer?.held(slot, of: shape).typed?.stringValue ?? index?.answer(of: shape, slot)?.value.map { "= " + $0.shown() } ?? ""
            return "\(now) → \(index?.covered(of: shape, slot).last?.value?.shown() ?? "–")"
        }
        guard let record = editor.shape(inFile: shape), let said = book?.said(of: record).first(where: { $0.key == slot }) else { return "" }
        let now = SaidWords.words(said)
        return "\(now) → \(said.covered ?? "–")"
    }

    /// Goes back to the formula for these shapes; lit, it is tried on the board, and ringed there.
    private func useFormula(_ words: String, about: String = "", for shapes: [ShapeID], isRinged: Bool = true, in session: WritingSession) -> WritingChoice {
        let slot = session.slot
        let use: @MainActor () -> Void = { [weak self, weak session] in
            guard let self, let session else { return }
            _ = writer?.useFormula(ofTypeFor: slot, on: shapes, step: step(of: session))
        }
        return WritingChoice(words, about: about, pick: use, tries: { [weak self, weak session] in
            guard let self, let session else { return {} }
            return tried(use, ringing: isRinged ? shapes.map { FormulaCell($0, slot) } : [], in: session)
        })
    }

    /// Makes a change of the file to be looked at, its values ringed; what it returns puts back what the shapes it changed said, and takes the
    /// rings off. Whatever closes the card's step first, it is put back in that step, which then comes to nothing.
    func tried(_ change: @MainActor () -> Void, ringing cells: [FormulaCell], in session: WritingSession) -> @MainActor () -> Void {
        let before = editor.file
        writing { change() }
        // What a row tried wrote is the field's, not somebody else's.
        if session.role == .cell { session.wrote = held(by: session) }
        // On any board: a name changed is said anew by every formula of the file that reads it.
        let records = before.everyBoard.flatMap { board in before[board].shapes.filter { editor.file[board][$0.id] != $0 } }
        for cell in cells { light?.marks[cell] = FormulaMark(.read) }
        editor.undoHistory.finishing(session.card) { [weak self, weak session] in
            guard let self, let session else { return }
            putBack(session)
        }
        return { [weak self, weak session] in
            guard let self, let session else { return }
            for cell in cells { light?.marks[cell] = nil }
            writer?.putBack(records, step: step(of: session))
            if session.role == .cell { session.wrote = held(by: session) }
        }
    }

    // MARK: The options of a choice

    func openChoices(_ options: [FieldOption], _ opening: FormulaOpening, _ standing: WritingSession.Standing) -> Bool {
        let cell = opening.cell, held = writer?.held(cell.slot, of: cell.shape).typed
        let session = list(opening, standing, step: FieldName.stepName("Change", words(of: cell.slot, on: cell.shape)))
        func set(_ words: String, _ value: JSONValue?) -> WritingChoice {
            WritingChoice(words) { [weak self, weak session] in
                guard let self, let session else { return }
                _ = writer?.set(value, at: FieldPath(field: cell.slot), of: cell.shape, step: step(of: session))
            }
        }
        session.choices = options.map { set($0.label, $0.value) }
        if held != nil { session.choices.append(set(FieldWords.none, nil)) }
        let typed = opening.typed?.lowercased()
        let lit = typed.flatMap { typed in options.firstIndex { $0.label.lowercased().hasPrefix(typed) } } ?? options.firstIndex { $0.value == held } ?? 0
        return showAlone(session, lit: lit)
    }

    // MARK: A list and nothing else

    private func list(_ opening: FormulaOpening, _ standing: WritingSession.Standing, step: String) -> WritingSession {
        let session = WritingSession(role: .list, opening: opening, standing: standing)
        session.stepName = step
        session.view.hasBox = false
        return session
    }

    /// Shows a list with the keyboard in it and a row lit.
    private func showAlone(_ session: WritingSession, lit: Int) -> Bool {
        session.lit = lit
        session.listed = session.choices
        session.view.showList(session.listed.map(\.row), lit: lit).hasKeyboard = true
        guard present(session, focus: session.view.list) else { return false }
        refresh(session)
        lightRow(lit, in: session)
        return true
    }
}
