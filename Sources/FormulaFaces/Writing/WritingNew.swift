import AppKit
import Canvas
import CanvasRPC
import Formulas
import Mentions
import TextEditing
import Types

// The next value of a shape: a line typed as it will read. The name first; it reads on to the value where the name ends
// (`NewValueLine`). Return adds it and the field goes on to the next line. On a type it is the next field of every shape of it: a name, then
// its kind.

extension InPlaceWriting {
    func openNew(_ opening: FormulaOpening, _ record: AnyShapeRecord, isWholeLine: Bool) -> Bool {
        guard record[RelationshipProperty.self] != true, let standing = standing(of: opening) else { return false }
        let session = WritingSession(role: .new, opening: opening, standing: standing, hasName: true)
        if record[TypeSchemaProperty.self] != nil { session.giver = record.id }
        session.takesMentions = session.giver == nil
        start(session, typed: opening.typed, isWholeLine: isWholeLine)
        wire(session)
        session.view.name?.onEnter = { [weak self, weak session] _ in
            guard let self, let session, !session.isEnding else { return }
            session.isInName = true
            session.choices = []
            refresh(session)
        }
        session.view.entry.onEnter = { [weak self, weak session] _ in
            guard let self, let session, !session.isEnding else { return }
            session.isInName = false
            listKinds(session)
        }
        guard present(session, focus: session.isInName ? session.view.name : session.view.entry) else { return false }
        refresh(session)
        if opening.typed != nil { session.view.entry.listMentions() }
        return true
    }

    /// A line with nothing in it yet, or what was left of one that has no name, with the likely name offered and what was typed on it at its
    /// end. The keyboard is in the name while there is none, and after it where something is typed already. A whole line typed elsewhere
    /// (`isWholeLine`, `/value`'s) stands by itself: what was left stays where it is.
    private func start(_ session: WritingSession, typed: String?, isWholeLine: Bool = false) {
        session.name = ""
        session.text = ""
        session.isFormula = false
        session.isFresh = false
        session.isNameOffered = false
        session.holdsLeft = false
        session.isChoosing = false
        session.isSaid = false
        session.problem = nil
        session.answered = ""
        session.choices = []
        session.lit = nil
        session.view.needsName = false
        // A whole line typed (`color = `) says its name, and is no more of what was left.
        let line = typed.map { NewValueLine.read($0, takesMentions: session.takesMentions) }.flatMap { $0.isPastName && !$0.name.isEmpty ? $0 : nil }
        if session.giver == nil, line == nil {
            if !isWholeLine, let left = writer?.held("", of: session.shape).formula?.draft {
                session.holdsLeft = true
                session.isFormula = FormulaEntry.isFormula(left)
                session.text = session.isFormula ? FormulaEntry.text(left) : left
            }
            if let likely = editor.ownNames?.likely(for: session.shape) {
                session.name = likely
                session.isNameOffered = true
            }
        }
        if let line {
            take(line, in: session)
        } else if let typed {
            if FormulaEntry.isFormula(typed) {
                let said = FormulaEntry.text(typed)
                (session.isFormula, session.isFresh) = (true, said.isEmpty)
                if !said.isEmpty { session.text = said }
            } else {
                session.text += typed
            }
        }
        session.isInName = line == nil && (session.giver != nil || (session.name.isEmpty && typed == nil))
        session.view.isFormula = session.isFormula
        session.view.name?.show(session.name)
        session.showText()
        session.taken = taken(session)
        if session.isFormula { readFormula(in: session) }
    }

    /// The field goes on to the line after the one added.
    private func nextLine(_ session: WritingSession) {
        start(session, typed: nil)
        // It has a value more than the list was made for.
        session.facts = nil
        session.answers = [:]
        session.isInName ? focusName(in: session) : focusValue(in: session)
        refresh(session)
    }

    // MARK: Typing

    /// What follows the name changed.
    func typedInNew(_ session: WritingSession) {
        if session.giver != nil {
            // A number where a kind goes is what every shape has there.
            if !session.isFormula, !session.isChoosing, FormulaEntry.number(session.text) != nil { makeFormula(session) }
        } else if !session.isFormula, session.name.trimmed.isEmpty || session.isNameOffered {
            // A name only offered gives way to one typed in the value: `nights 3`, `owner: Dana`.
            let line = NewValueLine.read(session.text)
            if line.isPastName, !line.name.isEmpty {
                // The name was typed where the value goes: only what comes after it stays there.
                session.text = ""
                session.showText()
                take(line, in: session)
            }
        }
        if session.isFormula { readFormula(in: session) }
        listKinds(session)
    }

    /// The name changed: it may carry the value after it.
    func nameChanged(in session: WritingSession) {
        guard let name = session.view.name else { return }
        if name.string.contains(where: \.isNewline) { name.show(name.string.split(whereSeparator: \.isNewline).joined(separator: " ")) }
        // What is typed takes the place of a name lent by the row that is lit.
        session.lent = nil
        putBack(session)
        session.lit = nil
        session.litWords = nil
        session.isNameOffered = false
        session.view.needsName = false
        guard session.role == .new else {
            session.name = name.string
            session.taken = nil
            return refresh(session)
        }
        let line = NewValueLine.read(name.string, takesMentions: session.takesMentions)
        // What stands after the name already is not typed over by what is typed in it.
        if line.isPastName, !line.name.isEmpty || session.isEmpty, line.text.isEmpty || session.isEmpty {
            take(line, in: session)
            focusValue(in: session)
            typedInNew(session)
            // An `@` typed after the name began the value, and lists what can be mentioned there.
            session.view.entry.listMentions()
        } else {
            session.name = name.string
            session.taken = taken(session)
            if session.isFormula { readFormula(in: session) }
        }
        refresh(session)
    }

    /// A line typed in one go, in its places.
    private func take(_ line: NewValueLine.Reading, in session: WritingSession) {
        session.name = line.name
        session.isNameOffered = false
        session.view.name?.show(line.name)
        if line.isFormula, !session.isFormula { makeFormula(session) }
        session.taken = taken(session)
        guard !line.text.isEmpty else { return }
        session.text = line.text
        session.showText()
    }

    /// Whether the formula typed reads, what it comes to, and the name it reads (`= sum(inside.points)` is `points`) where it can be
    /// had and none is typed.
    private func readFormula(in session: WritingSession) {
        session.problem = problem(in: session)
        session.asking?.cancel()
        guard session.giver == nil, session.problem == nil, !session.isEmpty else { return answer("", in: session) }
        if session.name.trimmed.isEmpty || session.isNameOffered, let named = (try? FormulaTree(reading: session.text))?.lastNameRead,
           session.name != named, whyTaken(named, in: session) == nil {
            session.name = named
            session.isNameOffered = true
            session.view.name?.show(named)
            session.taken = taken(session)
        }
        guard let index else { return }
        let formula = FormulaText(session.text, order: .labelsFirst), shape = session.shape, property = property(named: session.name.trimmed, in: session)
        session.asking = waiting(for: session) {
            await index.working(formula, filling: property, on: shape)
        } then: { field, session, evaluation in
            field.answer(evaluation?.value?.shown(today: index.today()) ?? "", in: session)
        }
    }

    /// Why the name can't be had; nil for one that can, and for none.
    func taken(_ session: WritingSession) -> String? {
        session.name.trimmed.isEmpty ? nil : whyTaken(session.name.trimmed, in: session)
    }

    func whyTaken(_ name: String, in session: WritingSession) -> String? {
        if let slot = property(named: name, in: session) {
            // A type says one formula for it, which stands in its rows.
            return session.giver.flatMap { definer?.formula(ofField: slot, in: $0) }.map { $0 == KeptFormula() } == false ? FieldWords.hasAlready(name) : nil
        }
        return editor.shape(inFile: session.shape).flatMap { book?.problem(withName: name, on: $0) }
    }

    /// The property the formula on the line fills, where its name is one's that takes a formula (`color`); nil for a value's, and for a line that
    /// is no formula.
    func property(named name: String, in session: WritingSession) -> String? {
        session.isFormula ? editor.shape(inFile: session.shape).flatMap { editor.formulaProperty(named: name, on: $0) } : nil
    }

    // MARK: The keyboard in it

    func focusValue(in session: WritingSession) {
        session.isInName = false
        let entry = session.view.entry
        entry.window?.makeFirstResponder(entry)
        entry.setSelectedRange(NSRange(location: (entry.string as NSString).length, length: 0))
    }

    func focusName(in session: WritingSession) {
        session.isInName = true
        guard let name = session.view.name else { return }
        name.window?.makeFirstResponder(name)
        name.selectAll(nil)
    }

    // MARK: Adding it

    /// Return in a line: it is added, and the field goes on to the next. With nothing typed it closes; a formula that doesn't read, and a
    /// name that is missing or can't be had, keep it open and say so.
    func returnedLine(_ session: WritingSession) {
        let hasName = !session.name.trimmed.isEmpty
        guard !session.isEmpty || (session.giver != nil && hasName) else { return finish(.escaped) }
        if isSaying(session), canAsk { return askOrTake(in: session) }
        if session.isFormula, session.problem != nil {
            session.isSaid = true
            return refresh(session)
        }
        if !hasName || session.taken != nil {
            session.view.needsName = !hasName
            focusName(in: session)
            return refresh(session)
        }
        if session.giver != nil, !session.isFormula, !session.isChoosing, kind(said: session.text) == nil { return focusValue(in: session) }
        addLine(session) ? nextLine(session) : refresh(session)
    }

    /// Puts what is typed in the file, as a step of its own: a value or a formula under its name, or, without one it can have, a draft that
    /// nothing counts until it has one. False for nothing to put there.
    func addLine(_ session: WritingSession) -> Bool {
        if let giver = session.giver { return addField(session, to: giver) }
        guard !session.isEmpty else { return false }
        let name = session.taken == nil ? session.name.trimmed : ""
        // What was left with no name, and is left again as it was.
        if name.isEmpty, session.holdsLeft, writer?.held("", of: session.shape).formula?.draft == (session.isFormula ? FormulaEntry.said(session.text) : session.text) { return true }
        var added = FieldWriter.Added.waiting
        writing {
            editor.undoHistory.group(FieldName.stepName("Add", name.isEmpty ? "value" : FieldName.words(ofKey: SchemaFields.key(forName: name) ?? name))) {
                if session.holdsLeft { writer?.put([session.shape: HeldValue()], as: "") }
                added = writer?.addValue(NewValueLine.Reading(name: name, text: session.text.trimmed, isFormula: session.isFormula), to: session.shape) ?? .waiting
            }
        }
        return added == .done
    }

    /// A kind was picked for the field: it is added, and the line goes on to the next.
    func add(_ kind: DefinedKind, in session: WritingSession) {
        guard let giver = session.giver else { return }
        if session.name.trimmed.isEmpty || session.taken != nil { return returnedLine(session) }
        addField(session, to: giver, kind: kind) ? nextLine(session) : refresh(session)
    }
}
