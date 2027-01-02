import AppKit
import Canvas
import DetailPanel
import Formulas
import Mentions
import QueryTranslation
import Types

// What the field says as it is typed in: the text marked as it reads, a slip once the caret is past it or Return asked, what the formula
// comes to at the right, and the list or the line by it.

extension InPlaceWriting {
    /// The slip of a text that doesn't read, as it is shown: never while the word is being written, but once the caret is past it with
    /// something after, or Return asked.
    private func shownProblem(of session: WritingSession) -> FormulaProblem? {
        guard session.isFormula, let problem = session.problem else { return nil }
        if session.isSaid { return problem }
        guard problem.kind == .slip, let range = problem.range else { return nil }
        let caret = session.view.entry.caret, after = session.text.dropFirst(range.upperBound)
        guard !(range.lowerBound...range.upperBound).contains(caret), let next = after.first, after.contains(where: { !$0.isWhitespace }) else { return nil }
        return next.isWhitespace || ".,()[]+-*/<>=&".contains(next) ? problem : nil
    }

    /// Shows the session's state: the text marked, the answer at the right, what stands by the field, and its size.
    func refresh(_ session: WritingSession) {
        let view = session.view, problem = shownProblem(of: session)
        view.isFormula = session.isFormula
        view.entry.takesMentions = session.takesMentions && !session.isFormula
        view.answer = session.isFormula ? session.answered : ""
        view.entry.mark(session.isFormula ? marks(of: session.text, problem: problem, look: view.look) : [])
        label(session)
        session.listed = listing(session, shown: problem)
        // Rows made again under the lit one (what a row comes to landed) are no row it was lit on.
        if let lit = session.lit, session.litWords != nil, !session.listed.indices.contains(lit) || session.listed[lit].row.words != session.litWords {
            putBack(session)
            session.lit = nil
            session.litWords = nil
        }
        if let lit = session.lit, let answer = session.listed[lit].formula.flatMap({ _ in session.listed[lit].answer }) { view.answer = answer }
        showList(session)
        let said = problem?.line ?? session.taken
        if said != session.said {
            session.said = said
            if let said { editor.announce(said) }
        }
        view.needsLayout = true
        resized()
        updateAim(session)
        holdHover(session)
        lightWritten(session)
    }

    /// What VoiceOver calls the field and its texts.
    private func label(_ session: WritingSession) {
        let view = session.view, words = words(of: session.slot, on: session.giver ?? session.shape), name = session.name.trimmed
        let label: String = switch session.role {
        case .new: name.isEmpty ? (session.giver == nil ? FieldWords.addValue : FieldWords.addField) : FieldWords.add(name)
        case .name: session.slot.isEmpty ? FieldWords.nameIt : FieldWords.rename(words)
        case .cell: session.isFormula ? FieldWords.formulaOf(words) : words
        case .list: session.opening.cell.content == .value ? words : WritingWords.typedOver(words)
        }
        view.cardAccessibilityLabel = label
        view.name?.setAccessibilityLabel(session.role == .name ? label : WritingWords.nameField)
        view.entry.setAccessibilityLabel(session.role != .new ? label : session.isFormula ? FieldWords.formulaOf(name.isEmpty ? FieldWords.valueName : name)
            : session.giver != nil ? WritingWords.kind(of: name) : name.isEmpty ? WritingWords.value : name)
        view.list?.setAccessibilityLabel(label)
    }

    /// What the formula's text is drawn in: what it reads in the purple of what is lit, and what lies between quietly.
    private func marks(of text: String, problem: FormulaProblem?, look: WritingStyle.Look) -> [WritingMark] {
        marks(ofFormula: text, problem: problem, look: look) + queryMarks(in: text)
    }

    /// What is in braces, colored as a query is.
    private func queryMarks(in text: String) -> [WritingMark] {
        var marks: [WritingMark] = []
        let characters = Array(text)
        for range in SuggestionReading.queries(in: text) {
            let inner = String(characters[range])
            for span in QueryColoring.spans(inner) {
                let from = range.lowerBound + inner.character(at: span.range.location), to = range.lowerBound + inner.character(at: NSMaxRange(span.range))
                marks.append(WritingMark(range: from..<to, color: WritingStyle.queryInk(span.role), isWrong: span.role == .invalid))
            }
        }
        return marks
    }

    private func marks(ofFormula text: String, problem: FormulaProblem?, look: WritingStyle.Look) -> [WritingMark] {
        FormulaPiece.of(text, problem: problem).map { piece in
            let color: NSColor = switch piece.part {
            case .reference: look.reference
            case .words: look.ink.withAlphaComponent(0.8)
            case .quiet: look.quiet
            }
            return WritingMark(range: piece.range, color: color, isWrong: piece.isWrong)
        }
    }

    /// The caret moved: a slip it has gone past is shown now, and the list is of what can stand where it is.
    func caretMoved(in session: WritingSession) {
        // As a letter is typed it moves before the text is heard to have changed, which shows all of this.
        guard session.typed == session.text else { return }
        if session.isFormula { refresh(session) }
        updateAim(session)
        lightWritten(session)
    }

    // MARK: The list by it

    private func showList(_ session: WritingSession) {
        let view = session.view
        guard !session.listed.isEmpty else { return view.hideList() }
        if session.lit.map({ !session.listed.indices.contains($0) || session.listed[$0].pick == nil }) == true { session.lit = nil }
        let list = view.showList(session.listed.map(\.row), lit: session.lit)
        list.hasKeyboard = session.isList
        list.onLight = { [weak self, weak session] index in
            guard let self, let session, !session.isEnding else { return }
            lightRow(index, in: session)
        }
        list.onPick = { [weak self, weak session] index in
            guard let self, let session, !session.isEnding else { return }
            pick(index, in: session)
        }
        list.onKey = { [weak self, weak session] key in
            guard let self, let session, !session.isEnding else { return false }
            return keyPressed(key, in: session)
        }
        list.onLeave = { [weak self, weak session] in
            guard let self, let session, !session.isEnding else { return }
            keyboardLeft(session)
        }
    }

    /// Lights a row, and tries on the board what it would do, where it has something to try.
    func lightRow(_ index: Int, in session: WritingSession) {
        guard session.listed.indices.contains(index) else { return }
        putBack(session)
        session.lit = index
        session.litWords = session.listed[index].row.words
        session.view.list?.light(index)
        let undo = session.listed[index].tries?()
        if let name = session.listed[index].name { lend(name, in: session) }
        // What the formula lit comes to stands at the right while it is lit, and goes back as it isn't.
        if let answer = session.listed[index].answer, session.listed[index].formula != nil { session.view.answer = answer }
        session.putBack = { [weak session] in
            undo?()
            guard let session, !session.isEnding else { return }
            session.view.answer = session.isFormula ? session.answered : ""
        }
        editor.announce(session.listed[index].row.spoken)
        lightWritten(session)
    }

    func pick(_ index: Int, in session: WritingSession) {
        guard session.listed.indices.contains(index), let pick = session.listed[index].pick else { return }
        guard session.isList else { return pick() }
        putBack(session)
        writing { pick() }
        finish(.kept)
    }

    /// A word of the formula said as it was meant.
    func mend(_ range: Range<Int>, with text: String, in session: WritingSession) {
        let entry = session.view.entry, units = entry.string.units(of: range)
        session.lit = nil
        guard entry.shouldChangeText(in: units, replacementString: text) else { return }
        entry.replaceCharacters(in: units, with: text)
        entry.didChangeText()
        entry.window?.makeFirstResponder(entry)
    }

    // MARK: What the formula comes to

    /// What the board says the formula came to on this shape; a type's comes to something else on each.
    func refreshAnswer(of session: WritingSession) {
        guard session.role == .cell, session.isFormula, session.giver == nil, session.problem == nil, !session.isEmpty else { return }
        if !SchemaDirectives.isField(session.slot) {
            let value = index?.answer(of: session.shape, session.slot)?.value
            // Several are said as how many: the field has room for one. A shape, which only a property that holds several is left with, is its title.
            func count(_ count: Int) -> String { "\(count) \(count == 1 ? "value" : "values")" }
            let words: String = switch value {
            case .list(let items)?: count(items.count)
            case .shape(let shape)?: title(of: shape).isEmpty ? count(1) : title(of: shape)
            case let value: value?.shown() ?? ""
            }
            return answer(words, in: session)
        }
        guard let said = editor.shape(inFile: session.shape).flatMap({ record in book?.said(of: record).first { $0.key == session.slot } }),
              case .worked(let worked) = said.words else { return }
        if case .trouble = worked { return answer("", in: session) }
        if case .coming = worked { return }
        answer(worked.spoken ?? "", in: session)
    }

    /// Says what the formula comes to, and tells VoiceOver once the typing pauses.
    func answer(_ words: String, in session: WritingSession) {
        guard words != session.answered else { return }
        session.answered = words
        session.view.answer = words
        resized()
        session.pause?.cancel()
        guard !words.isEmpty else { return }
        session.pause = editor.scheduler.schedule(after: .milliseconds(700)) { [weak self, weak session] in
            guard let self, let session, self.session === session, !session.answered.isEmpty else { return }
            editor.announce("= \(session.answered)")
        }
    }
}
