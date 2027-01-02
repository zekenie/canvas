import Canvas
import CanvasRPC
import Formulas
import Foundation

// What the panel and the cards say of formulas: for each value of a shape, the answer a formula gave where nothing is typed, what the
// type's formula comes to under what stands over it (struck out), and the formula itself, worded, with what is wrong with it. What
// typing in one writes is `FormulaEntry`'s.

/// What one value of a shape says of formulas.
public struct FormulaSay: Equatable {
    /// The formula that fills the value, or stands under what is typed, as the line under it says it.
    public struct Line: Equatable {
        /// As a person reads it, with no `=` before.
        public var text: String
        /// The shape's own, which is edited where it stands; a type's is the type's to change.
        public var isOwn: Bool
        /// Left half written: it works nothing out.
        public var isDraft: Bool
        /// Where in `text`, in characters, what is wrong with it is.
        public var wrong: Range<Int>?
        /// What is wrong with it, in a line, for whoever says it in words.
        public var problem: String?

        public init(text: String, isOwn: Bool, isDraft: Bool = false, wrong: Range<Int>? = nil, problem: String? = nil) {
            self.text = text
            self.isOwn = isOwn
            self.isDraft = isDraft
            self.wrong = wrong
            self.problem = problem
        }

        /// The line as it is said while its text is typed in, with the caret `caret` characters in: what is wrong with it waits until the
        /// caret is past it, and what is wrong with its end until it is done. As it is for nil: nobody types in it.
        func said(whileTypedAt caret: Int?) -> Line {
            guard let caret, let wrong, caret <= wrong.upperBound || wrong.upperBound >= text.count else { return self }
            var line = self
            line.wrong = nil
            line.problem = nil
            return line
        }
    }

    /// What the formula came to where nothing is typed; nil while nothing fills the value, a value stands over it, or no answer
    /// has come.
    public var answer: Worked?
    /// What the type's formula comes to where the shape says something of its own over it.
    public var covered: String?
    public var line: Line?

    public init(answer: Worked? = nil, covered: String? = nil, line: Line? = nil) {
        self.answer = answer
        self.covered = covered
        self.line = line
    }

    /// The words of an answer, as the value's own cell says them: a trouble in a few words, what is nothing quietly.
    public var answerWords: String? {
        switch answer {
        case .value(let text)?: text
        case .box(let on)?: on ? "yes" : "no"
        case .nothing(let words)?: words
        case .trouble(let short, _, _)?: short
        case .coming?, nil: nil
        }
    }

    /// Whether something is worked out: an answer, a yes or no or nothing, after its `=`; not a trouble, which has no answer.
    public var isWorkedOut: Bool {
        switch answer {
        case .value?, .box?, .nothing?: true
        case .trouble?, .coming?, nil: false
        }
    }

    /// The answer as VoiceOver says it in a value's place: `48.5, worked out`; a trouble whole. Nil for none.
    @MainActor public var spokenAnswer: String? {
        answer?.spoken.map { isWorkedOut ? "\($0), \(TypesStyle.workedOut)" : $0 }
    }

    /// Whether the answer is a yes or no, and which.
    public var box: Bool? {
        if case .box(let on)? = answer { on } else { nil }
    }

    /// Why the answer is none, whole.
    public var trouble: String? {
        if case .trouble(_, let message, let waits)? = answer, !waits { message } else { nil }
    }
}

extension FieldBook {
    /// What the value of the field says of formulas on a shape; nil where there is nothing to say.
    public func say(of record: AnyShapeRecord, field: Resolved.Field) -> FormulaSay? {
        guard !isReading, let editor, let formulas = editor.formulas else { return nil }
        let say = FormulaSay(answer: worked(of: record.id, field: field), covered: covered(of: record.id, field: field),
                             line: line(of: record, field: field, formulas: formulas))
        return say.answer == nil && say.covered == nil && say.line == nil ? nil : say
    }

    /// Each value of a shape that has something to say of formulas, by its key.
    public func says(of record: AnyShapeRecord, fields: [Resolved.Field]) -> [String: FormulaSay] {
        var says: [String: FormulaSay] = [:]
        for field in fields { if let say = say(of: record, field: field) { says[field.field.name] = say } }
        return says
    }

    /// The formula under the value: the shape's own, or a draft of one, else the type's.
    private func line(of record: AnyShapeRecord, field: Resolved.Field, formulas: FormulaIndex) -> FormulaSay.Line? {
        let key = field.field.name, kept = record[FormulasProperty.self]?[key], names = formulas.key(of: record)
        if let draft = kept?.draft {
            if key.isEmpty { return FormulaSay.Line(text: liveWords(ofUnnamed: draft), isOwn: true, isDraft: true) }
            let problem = names.flatMap { formulas.problem(with: FormulaEntry.formula(draft, over: kept, for: $0, in: formulas), for: $0) }
            return FormulaSay.Line(text: draft, isOwn: true, isDraft: true, wrong: problem.map { $0.range ?? 0..<draft.count }, problem: problem?.line)
        }
        if kept?.formula != nil, let formula = formulas.formula(of: record.id, key, from: .own) {
            // One that is kept read when it was: whether it still does its answer tells, showing or under what is typed over it.
            let isInTrouble = ([formulas.answer(of: record.id, key)] + formulas.covered(of: record.id, key)).contains { $0?.source == .own && $0?.problem != nil }
            let problem = isInTrouble ? names.flatMap { formulas.problem(with: formula, for: $0) } : nil
            return FormulaSay.Line(text: formula.text, isOwn: true, wrong: problem.map { $0.range ?? 0..<formula.text.count }, problem: problem?.line)
        }
        guard !field.isOwn, field.field.formula != nil, let formula = formulas.formula(of: record.id, key, from: .giver(field.source)) else { return nil }
        let problem = formulas.problem(ofGiver: field.source, key).flatMap { _ in formulas.problem(with: formula, for: FormulaNamesKey([field.source])) }
        return FormulaSay.Line(text: formula.text, isOwn: false, wrong: problem.map { $0.range ?? 0..<formula.text.count }, problem: problem?.line)
    }
}

extension FieldBook {
    /// The field a path names on a shape: one its types name, else one of its own, of the kind it is now.
    func field(at path: FieldPath, of shape: ShapeID, types: [ShapeID]) -> Resolved.Field? {
        if let found = field(at: path, types: types) { return found }
        guard let name = path.field, let record = editor?.shape(inFile: shape), let own = own(of: record).first(where: { $0.field.name == name }) else { return nil }
        return field(at: path, from: own)
    }
}
