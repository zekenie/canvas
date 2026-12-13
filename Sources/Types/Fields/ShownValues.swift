import Canvas
import CanvasRPC
import Formulas
import Titles

// What a shape's values read as to whatever only shows them (Find's texts, the first value in the issue list and on an arrow's
// pill, a row, the form): the values typed on it, with the answers of formulas laid over the slots that have none. Whatever
// writes a value, checks one, sends one to a model or titles a note reads what is typed (`FieldValuesProperty`) and never
// this: an answer is not the shape's, and is gone with the formula.

/// A shape's values as they are shown: typed ones and worked-out ones, and the trouble where a formula has none to give.
public struct ShownValues: Equatable, Sendable {
    /// Every value, typed or worked out, by the field's key.
    public private(set) var values: FieldValues
    /// The keys whose value is worked out: no value is typed under them.
    public private(set) var workedOut: Set<String> = []
    /// What a formula that answered no value says of the slot, by the field's key.
    public private(set) var problems: [String: FormulaProblem] = [:]

    /// The values typed, with `answers` (by slot) laid over the slots that have no typed value: a blank answer shows nothing, a
    /// problem is kept as the trouble, a property's answer (a slot that starts `$`) is none of the values, and a shape an
    /// answer holds is what `title` calls it.
    public init(typed: FieldValues = FieldValues(), answers: [String: FormulaAnswer] = [:], title: (ShapeID) -> String? = { _ in nil }) {
        values = typed
        for (key, answer) in answers.sorted(by: { $0.key < $1.key }) where !key.hasPrefix("$") && typed[key] == nil {
            switch answer.outcome {
            case .value(let answer):
                guard let shown = Self.said(answer, title: title) else { continue }
                values[key] = shown
                workedOut.insert(key)
            case .problem(let problem):
                problems[key] = problem
            }
        }
    }

    /// Whether the value under the key is worked out.
    public func isWorkedOut(_ key: String) -> Bool { workedOut.contains(key) }

    /// An answer as the values of a note would hold it, a shape by its title; nil for one that says nothing.
    static func said(_ answer: FormulaValue, title: (ShapeID) -> String?) -> JSONValue? {
        answer.isBlank ? nil : FieldValues.pruned(json(of: answer, title: title))
    }

    private static func json(of value: FormulaValue, title: (ShapeID) -> String?) -> JSONValue {
        switch value {
        case .shape(let id): .string(title(id) ?? "")
        case .list(let items): .array(items.map { json(of: $0, title: title) })
        case .group(let members): .object(members.mapValues { json(of: $0, title: title) })
        default: value.json
        }
    }
}

extension FieldBook {
    /// What a shape's values show as: the values typed on it, and under each key none is typed under, the answer of the formula
    /// that fills it, as the engine has it now (none until its first answer lands). A reading's book, which holds no answers,
    /// shows what is typed.
    public func shown(of record: AnyShapeRecord) -> ShownValues {
        let typed = record[FieldValuesProperty.self] ?? FieldValues()
        guard !isReading, let editor, let answers = editor.formulas?.answers(of: record.id), !answers.isEmpty else { return ShownValues(typed: typed) }
        return ShownValues(typed: typed, answers: answers) { id in editor.shape(inFile: id).flatMap { editor.registry.title(of: $0) } }
    }
}

/// What a worked-out value says: the answer a formula came to on a note.
public enum Worked: Equatable, Sendable {
    /// The value as its field would say it typed, after the `=`.
    case value(String)
    /// A yes or no, as the box.
    case box(Bool)
    /// The answer is nothing, and why: `no orders`, or `–`.
    case nothing(String)
    /// The formula has no answer: its short words and whole message, and whether it only waits for what has one of its own.
    case trouble(short: String, message: String, waits: Bool)
    /// No answer has come yet: nothing shows but the name.
    case coming

    /// What the words of the answer are, for what reads it out: the message of a trouble in place of the value.
    public var spoken: String? {
        switch self {
        case .value(let text): text
        case .box(let on): on ? "yes" : "no"
        case .nothing(let words): words
        case .trouble(_, let message, _): message
        case .coming: nil
        }
    }
}

extension Worked {
    /// What a formula's answer says on a shape (none yet: `.coming`), written as a typed value of its field would be: a number by
    /// the field's way of writing its numbers (`grouped`), a day or a choice as a row shows a stored one, a shape as `title` calls it.
    @MainActor
    static func of(_ answer: FormulaAnswer?, kind: FieldKind, grouped: Bool, title: @escaping (ShapeID) -> String?) -> Worked {
        guard let answer else { return .coming }
        switch answer.outcome {
        case .problem(let problem):
            return .trouble(short: problem.short, message: problem.line, waits: problem.kind == .waits)
        case .value(let value):
            if value.isBlank { return .nothing(answer.nothing) }
            if kind == .plain(.yesNo), case .yes(let on) = value { return .box(on) }
            return .value(text(of: value, kind: kind.plainKind, grouped: grouped, title: title))
        }
    }

    private static func text(of value: FormulaValue, kind: PlainKind?, grouped: Bool, title: @escaping (ShapeID) -> String?) -> String {
        switch (value, kind) {
        case (.number(let number), _):
            return FieldNumbers.text(ofAnswer: number, grouped: grouped)
        case (.day(let day), .date?), (.day(let day), .dateTime?):
            return FieldText.shown(.string(day.iso), as: kind ?? .date)
        case (_, .choice?):
            return FieldText.shown(value.json, as: kind ?? .text)
        default:
            return value.shown(today: nil, grouped: grouped, title: title)
        }
    }
}

extension FieldBook {
    /// What a field of a shape says where a formula fills it, as the field's row would say it; nil where no answer has come.
    @MainActor
    public func worked(of shape: ShapeID, field: Resolved.Field) -> Worked? {
        guard let editor else { return nil }
        let answer = editor.formulas?.answer(of: shape, field.field.name)
        let said = Worked.of(answer, kind: kind(of: field), grouped: editor.fieldNumbers?.isGrouped(field) == true) { id in
            editor.shape(inFile: id).flatMap { editor.registry.title(of: $0) }
        }
        return said == .coming ? nil : said
    }
}

extension FieldKind {
    /// The plain kind a plain row is.
    var plainKind: PlainKind? {
        if case .plain(let kind) = self { return kind }
        return nil
    }
}
