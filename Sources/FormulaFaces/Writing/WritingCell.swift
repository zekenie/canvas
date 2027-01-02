import AppKit
import Canvas
import CanvasRPC
import Formulas
import Mentions
import TextEditing
import Types

// A value or a formula that stands somewhere, written over where it stands.

extension InPlaceWriting {
    // MARK: Opening

    func openValue(_ opening: FormulaOpening, _ record: AnyShapeRecord) -> Bool {
        let cell = opening.cell, held = writer?.held(cell.slot, of: cell.shape) ?? HeldValue()
        guard let book, let standing = standing(of: opening), let field = book.all(of: record).first(where: { $0.field.name == cell.slot }) else { return false }
        let startsFormula = opening.typed.map(FormulaEntry.isFormula) == true
        let isFormula = startsFormula || opening.part == .formula || (opening.typed == nil && held.typed == nil && held.formula?.draft != nil)
        if !isFormula {
            switch book.kind(of: field) {
            case .plain(.yesNo): return opening.typed == nil && flip(opening, record)
            case .plain(.choice(let options)) where !options.isEmpty: return openChoices(options, opening, standing)
            case let kind where kind.hasMore: return openCard(of: opening, at: standing.anchor)
            default: break
            }
        }
        let session = WritingSession(role: .cell, opening: opening, standing: standing)
        session.isFormula = isFormula
        session.isFresh = startsFormula
        session.stepName = FieldName.stepName("Change", FieldName.words(of: field.field))
        session.takesMentions = book.takesMentions(field)
        if field.isOwn { session.typing = OwnValueTyping(cell.slot, of: record, in: book) }
        if opening.part == .formula, held.formula == nil, case .giver(let giver)? = index?.sources(of: cell.shape)[cell.slot] { session.giver = giver }
        load(session)
        if startsFormula { session.text = "" }
        session.openedText = session.text
        return show(session, typed: startsFormula ? nil : opening.typed)
    }

    /// A type's formula, which all its shapes have; or, over what a property shows (the dot of a color), which is no value to type over, the
    /// formula that gave it: the shape's own, or its type's.
    func openFormula(_ opening: FormulaOpening, _ record: AnyShapeRecord) -> Bool {
        let cell = opening.cell
        guard let source = source(of: cell, record), let standing = standing(of: opening) else { return false }
        let session = WritingSession(role: .cell, opening: opening, standing: standing)
        if case .giver(let giver) = source { session.giver = giver }
        session.isFormula = true
        session.stepName = FieldName.stepName("Change", words(of: cell.slot, on: cell.shape))
        load(session)
        session.openedText = session.text
        return show(session, typed: opening.typed.map(FormulaEntry.text))
    }

    /// Whose formula it is, where a formula alone is written; nil where there is none.
    private func source(of cell: FormulaCell, _ record: AnyShapeRecord) -> FormulaSource? {
        // A property's slot on a shape with no values has a formula of its own or none, and one is written there from nothing.
        guard cell.content == .formula else { return index?.sources(of: cell.shape)[cell.slot] ?? (editor.writesSlot(cell.slot, of: record) ? .own : nil) }
        return record[TypeSchemaProperty.self] != nil && isThere(cell.slot, in: cell.shape) ? .giver(cell.shape) : nil
    }

    /// Whether a type has what the formula fills: a field of its own, or a property its shapes may take one for.
    private func isThere(_ slot: String, in type: ShapeID) -> Bool {
        SchemaDirectives.isField(slot) ? definer?.fields(of: type).contains { $0.key == slot } == true : editor.shape(inFile: type)?[TypeSchemaProperty.self] != nil
    }

    /// What the file says now, which the field opens with, and goes by again once somebody else has written it.
    private func load(_ session: WritingSession) {
        if let giver = session.giver {
            session.fieldBefore = definer?.before(ofField: session.slot, in: giver)
            session.before = HeldValue(formula: session.fieldBefore?.kept)
        } else {
            session.before = writer?.held(session.slot, of: session.shape) ?? HeldValue()
        }
        session.wrote = held(by: session)
        session.text = session.isFormula ? formulaText(of: session) : valueText(of: session)
        session.isSaid = session.isFormula && session.before.formula?.draft != nil
        session.problem = problem(in: session)
    }

    /// What is in the file where a session writes.
    func held(by session: WritingSession) -> HeldValue {
        if let giver = session.giver { return HeldValue(formula: definer?.formula(ofField: session.slot, in: giver)) }
        return writer?.held(session.slot, of: session.shape) ?? HeldValue()
    }

    /// A formula as it is worded for the shape or the type it is written for, or as it was left half written.
    private func formulaText(of session: WritingSession) -> String {
        guard let kept = session.before.formula else { return "" }
        return kept.draft ?? kept.formula.map { index?.worded($0, for: names(for: session)).text ?? $0.text } ?? ""
    }

    /// The text a value is typed over: what it says now, a shape it mentions a mention still.
    private func valueText(of session: WritingSession) -> String {
        if session.takesMentions, case .string(let text)? = session.before.typed, MentionText.mayMention(stored: text) { return singleLine(text) }
        let said = editor.shape(inFile: session.shape).flatMap { record in book?.said(of: record).first { $0.key == session.slot } }
        return switch said?.words {
        case .typed(let text)?, .worked(.value(let text))?: MentionText(plain: text).stored
        case .worked(.box(let on))?, .box(let on)?: on ? "yes" : "no"
        case .draft?, .worked?, .nothing?, nil: ""
        }
    }

    /// A text with each line break a space.
    private func singleLine(_ text: String) -> String { text.split(whereSeparator: \.isNewline).joined(separator: " ") }

    /// Puts the field over the words: a value's all selected, a formula's with the caret at its end, or what was typed on it in their place.
    private func show(_ session: WritingSession, typed: String?) -> Bool {
        let view = session.view
        view.isFormula = session.isFormula
        wire(session)
        session.showText(selectingAll: !session.isFormula)
        refreshAnswer(of: session)
        guard present(session, focus: view.entry) else { return false }
        if let typed {
            view.entry.show(typed)
            textChanged(in: session)
            view.entry.listMentions()
        } else {
            refresh(session)
        }
        return true
    }

    /// The hooks of the field's texts.
    func wire(_ session: WritingSession) {
        let view = session.view
        view.entry.host(editor.mentions, owner: session.shape)
        func hook(_ body: @escaping @MainActor (InPlaceWriting, WritingSession) -> Void) -> @MainActor () -> Void {
            { [weak self, weak session] in
                guard let self, let session, !session.isEnding else { return }
                body(self, session)
            }
        }
        view.entry.onChange = hook { $0.textChanged(in: $1) }
        view.entry.onCaretMove = hook { $0.caretMoved(in: $1) }
        view.name?.onChange = hook { $0.nameChanged(in: $1) }
        for text in [view.entry, view.name].compactMap({ $0 }) {
            text.onCompose = hook { writing, _ in
                view.needsLayout = true
                writing.resized()
            }
            text.onLeave = hook { $0.keyboardLeft($1) }
            text.onKey = { [weak self, weak session] key in
                guard let self, let session, !session.isEnding else { return false }
                return keyPressed(key, in: session)
            }
        }
    }

    /// The keyboard left one of the field's texts, or its list. Gone to another, or to its list, it is still the field's; taken anywhere else (Find, a pane
    /// of the window), the field closes.
    func keyboardLeft(_ session: WritingSession) {
        _ = editor.scheduler.schedule(after: .zero) { [weak self, weak session] in
            guard let self, let session, self.session === session, let window = session.view.window,
                  (window.firstResponder as? NSView)?.isDescendant(of: session.view) != true else { return }
            finish(.left)
        }
    }

    // MARK: Typing

    func textChanged(in session: WritingSession) {
        // What was tried on the board is put back before what is typed is written, and the list is open again.
        putBack(session)
        session.lit = nil
        session.litWords = nil
        session.isListShut = false
        session.many = nil
        clearAim(in: session)
        let entry = session.view.entry
        var text = session.typed
        func show(_ changed: String) {
            session.text = changed
            session.showText(fromEnd: (entry.textStorage?.length ?? 0) - entry.selectedRange().location)
            text = changed
        }
        // A line break pasted in is a space.
        if text.contains(where: \.isNewline) { show(singleLine(text)) }
        // What follows a name is typed after what ends it: a space there is no part of it.
        if session.role == .new, text.first?.isWhitespace == true { show(String(text.drop { $0.isWhitespace })) }
        // `=` is the one sign: at the start of a value it makes it a formula, and at the start of a formula it is the one that stands there.
        if FormulaEntry.isFormula(text) {
            if !session.isFormula {
                // A formula names shapes in words of its own.
                text = MentionText.plainText(stored: text)
                makeFormula(session)
            }
            show(String(text.drop { $0.isWhitespace }.dropFirst().drop { $0.isWhitespace }))
        } else if !session.isFormula, looksLikeCall(text), !isText(session), !MentionText(stored: text).mentionsAny {
            makeFormula(session)
            text = session.typed
        }
        session.text = text
        session.isSaid = false
        session.role == .new ? typedInNew(session) : write(session)
        evaluate(session)
        refresh(session)
    }

    /// Whether what is typed is a field of text, in which what looks like a formula is words.
    private func isText(_ session: WritingSession) -> Bool {
        guard session.role == .cell, let field = field(of: session), !field.isOwn else { return false }
        return book?.kind(of: field) == .plain(.text)
    }

    private func field(of session: WritingSession) -> Resolved.Field? {
        editor.shape(inFile: session.shape).flatMap { record in book?.all(of: record).first { $0.field.name == session.slot } }
    }

    /// Whether a text begins with a function called: `sum(`.
    func looksLikeCall(_ text: String) -> Bool {
        let trimmed = text.drop { $0.isWhitespace }, head = trimmed.prefix { $0.isLetter }
        guard !head.isEmpty, trimmed.dropFirst(head.count).drop(while: { $0 == " " }).first == "(" else { return false }
        return functionTable.function(named: String(head)) != nil
    }

    func makeFormula(_ session: WritingSession) {
        session.isFormula = true
        session.isFresh = true
        session.view.isFormula = true
        if session.role == .new { session.taken = taken(session) }
    }

    /// Delete in a formula that began with `=` and has nothing in it: it is a value again.
    func makeValue(_ session: WritingSession) {
        session.isFormula = false
        session.isFresh = false
        session.problem = nil
        session.answered = ""
        session.view.isFormula = false
        if session.role == .new { session.taken = taken(session) }
        refresh(session)
    }

    // MARK: Writing it

    /// Writes what is typed so far. The value is the shape's own, and the formula under it, its own or its type's, stays. Of a formula the
    /// last text that reads stands in the file, and one that doesn't is kept beside it.
    private func write(_ session: WritingSession) {
        if session.isFormula {
            session.problem = problem(in: session)
            if session.isEmpty || session.problem != nil { session.answered = "" }
            writeFormula(session, isDone: false)
        } else {
            writing {
                let value = value(of: session.text, for: session), step = step(of: session)
                if let typing = session.typing {
                    writer?.set(value, typedIn: typing, step: step)
                } else {
                    writer?.set(value, at: FieldPath(field: session.slot), of: session.shape, step: step)
                }
            }
        }
        session.wrote = held(by: session)
    }

    private func writeFormula(_ session: WritingSession, isDone: Bool) {
        writing {
            if let giver = session.giver {
                definer?.writeFormula(session.text, ofField: session.slot, in: giver, isDone: isDone, before: session.fieldBefore,
                                      joining: editor.card?.id == AnyHashable(session.card) ? session.card : nil)
            } else {
                // A number and nothing else is done as it is typed: it is the value.
                writer?.writeOwnFormula(session.text, ofValue: session.slot, on: session.shape, isDone: isDone || FormulaEntry.number(session.text) != nil,
                                        before: session.before, step: step(of: session))
            }
        }
    }

    /// A text as it is kept for the value: as its field reads it, or, for one of the shape's own, as it looks.
    private func value(of text: String, for session: WritingSession) -> JSONValue? {
        guard !text.trimmed.isEmpty else { return nil }
        guard let field = field(of: session), !field.isOwn, let kind = book?.kind(of: field) else { return FieldText.value(from: text) }
        switch kind {
        case .plain(.text): return FieldText.value(from: text, as: .text)
        case .plain(let kind): return FieldText.value(from: text.trimmed, as: kind)
        case .either(.plain(let first), .plain(let second)): return FieldText.value(from: text.trimmed, asOneOf: [first, second])
        default: return FieldText.value(from: text)
        }
    }

    /// What is wrong with the formula typed, by the text as it is in the field; nil for one that reads, and for none.
    func problem(in session: WritingSession) -> FormulaProblem? {
        guard session.isFormula, !session.isEmpty, let index, let key = names(for: session) else { return nil }
        let over = held(by: session).formula.flatMap { $0.formula == nil ? nil : $0 } ?? session.before.formula
        let formula = FormulaEntry.formula(session.text, over: over, for: key, in: index)
        if let problem = index.problem(with: formula, for: key) { return problem }
        // What titles a type's notes is made from their typed fields alone.
        guard let giver = session.giver, lightSlot(of: session) == TitleSource.slot else { return nil }
        return book?.problem(withTitle: index.bound(formula, for: key), of: giver)
    }

    // MARK: Return

    func returned(_ session: WritingSession) {
        guard session.isFormula else { return finish(.kept) }
        if session.isEmpty {
            // Nothing typed changes nothing; a formula emptied goes.
            if session.text != session.openedText { writeFormula(session, isDone: true) }
            return finish(.kept)
        }
        // Words that read as no formula are for the model, or for the one formula in words they say.
        if isSaying(session), canAsk { return askOrTake(in: session) }
        // One that doesn't read is said, and the field stays open.
        if session.problem != nil {
            session.isSaid = true
            return refresh(session)
        }
        let over = session.giver.flatMap { session.fieldBefore?.kept.formula == nil ? typedOver(by: $0, session.slot) : nil } ?? []
        guard !over.isEmpty else { return finish(.kept) }
        end(session, .kept)
        if !offerFirstFormula(over: over, after: session) { session.opening.closed(.kept) }
    }

    /// The shapes that say something of their own under a field whose definition is this type's, by title.
    private func typedOver(by giver: ShapeID, _ slot: String) -> [ShapeID] {
        guard let instances = editor.types?.allInstances(of: giver) else { return [] }
        let shapes = instances.filter { id in
            guard writer?.held(slot, of: id) != HeldValue(), let record = editor.shape(inFile: id) else { return false }
            return book?.fields(of: record).field(named: slot)?.source == giver
        }
        return byTitle(shapes)
    }

    func byTitle(_ shapes: some Sequence<ShapeID>) -> [ShapeID] {
        shapes.map { ($0, title(of: $0)) }.sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }.map(\.0)
    }

    // MARK: A change of somebody else's

    /// Takes in what somebody else wrote where the field is open. False where there is nothing left to write.
    func hearOthers(_ session: WritingSession) -> Bool {
        guard let record = editor.shape(inFile: session.shape) else { return true }
        // What is typed in a line is nowhere else yet: the line stays for it to be read and taken somewhere.
        if session.role == .new, !session.isEmpty { return true }
        if editor.isReadOnly(inFile: session.shape) { return false }
        switch session.role {
        case .new:
            return session.giver == nil ? record[TypeSchemaProperty.self] == nil : record[TypeSchemaProperty.self] != nil
        case .name:
            return session.isRenamed || field(of: session)?.isOwn == true
        case .list:
            return true
        case .cell:
            let now = held(by: session)
            if let giver = session.giver {
                guard isThere(session.slot, in: giver) else { return false }
            } else if SchemaDirectives.isField(session.slot), field(of: session) == nil, session.wrote != HeldValue() {
                return false
            }
            guard now != session.wrote else { return true }
            if session.giver == nil, SchemaDirectives.isField(session.slot) { session.isFormula = now.typed == nil && now.formula != nil }
            session.isFresh = false
            load(session)
            session.openedText = session.text
            session.view.isFormula = session.isFormula
            session.showText()
            session.answered = ""
            refreshAnswer(of: session)
            refresh(session)
            return true
        }
    }

    // MARK: What a press does at once

    /// A box ticked or not: the other one is the shape's own.
    private func flip(_ opening: FormulaOpening, _ record: AnyShapeRecord) -> Bool {
        let said = book?.said(of: record).first { $0.key == opening.cell.slot }
        let isOn = switch said?.words {
        case .box(let on)?, .worked(.box(let on))?: on
        default: false
        }
        guard writer?.set(.bool(!isOn), at: FieldPath(field: opening.cell.slot), of: opening.cell.shape) == true else { return false }
        opening.closed(.kept)
        return true
    }

    /// A struck-out answer pressed: the shape goes back to its type's formula.
    func useTypesFormula(_ opening: FormulaOpening) -> Bool {
        guard writer?.useFormula(ofTypeFor: opening.cell.slot, on: [opening.cell.shape]) == true else { return false }
        opening.closed(.kept)
        return true
    }

    /// A value with more in it (a list, a group) has a card of its own.
    private func openCard(of opening: FormulaOpening, at anchor: CGRect) -> Bool {
        editor.fieldCards?.open(FieldCardRequest(shape: opening.cell.shape, target: .field(FieldPath(field: opening.cell.slot)), mode: .values, isReadOnly: false,
                                                 rowRect: anchor, rowRectNow: { [weak editor] in editor?.formulaPlace(for: opening.cell)?.rect },
                                                 closed: { opening.closed(.escaped) }, tabbedOut: { opening.closed(.tabbed(back: !$0)) })) ?? false
    }
}
