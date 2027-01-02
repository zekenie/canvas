import Canvas
import CanvasRPC
import Formulas
import Titles

// A shape's values as words, for whatever says several of them in a line: a frame's tab, the foot of a subboard's card, an arrow's pill.
// A row of a note says the same of one value, with more room for it.

/// One value of a shape, as a line of them says it: `cost 1480`, `= 24` worked out.
public struct SaidValue: Equatable, Sendable {
    public enum Words: Equatable, Sendable {
        case typed(String)
        case box(Bool)
        /// What a formula came to, after a quiet `=`.
        case worked(Worked)
        /// A formula left half written, where nothing else shows.
        case draft(String)
        /// Nothing is there yet.
        case nothing
    }

    /// What it is kept under; empty for a draft with no name yet.
    public let key: String
    public let name: String
    public let words: Words
    /// What its type's formula comes to, where the shape says something of its own over it; nil for nothing covered.
    public let covered: String?
    /// The shape has it of its own: no type of it names it, so it can be called something else where it stands.
    public let isOwn: Bool

    public init(key: String, name: String, words: Words, covered: String? = nil, isOwn: Bool = false) {
        self.key = key
        self.name = name
        self.words = words
        self.covered = covered
        self.isOwn = isOwn
    }

    /// Whether a line has anything to say of it: not a value with nothing in it, nor a box nobody ticked.
    var isWorthALine: Bool {
        switch words {
        case .typed, .box(true), .draft: true
        case .worked(.coming), .worked(.box(false)): covered != nil
        case .worked: true
        case .box(false), .nothing: covered != nil
        }
    }

    /// Whether it goes before the plain typed ones: worked out, half written, or typed over a formula.
    private var comesFirst: Bool {
        switch words {
        case .worked, .draft: true
        case .typed, .box, .nothing: covered != nil
        }
    }

    /// The values a line says, in the order it says them: what is worked out first, then what is typed, each as the shape has them.
    public static func inALine(_ values: [SaidValue]) -> [SaidValue] {
        let said = values.filter(\.isWorthALine)
        return said.filter(\.comesFirst) + said.filter { !$0.comesFirst }
    }
}

extension FieldBook {
    /// What each of a shape's values says, its types' fields and then its own (`all(of:)`). None for a type's own note, whose fields
    /// are its shapes'.
    public func said(of record: AnyShapeRecord) -> [SaidValue] {
        guard record[TypeSchemaProperty.self] == nil else { return [] }
        let fields = all(of: record)
        guard !fields.isEmpty else { return [] }
        let typed = record[FieldValuesProperty.self] ?? FieldValues(), types = record[IsAProperty.self]?.map(\.shape) ?? []
        let drafts = record[FormulasProperty.self]
        return fields.map { field in
            let key = field.field.name
            return SaidValue(key: key, name: FieldName.words(of: field.field), words: words(of: field, typed: typed[key], draft: drafts?[key]?.draft, on: record.id, types: types),
                             covered: covered(of: record.id, field: field), isOwn: field.isOwn)
        }
    }

    /// What one value says: what is typed, else what a formula came to, else a draft.
    private func words(of field: Resolved.Field, typed: JSONValue?, draft: String?, on shape: ShapeID, types: [ShapeID]) -> SaidValue.Words {
        if let typed = typed.flatMap(FieldValues.pruned) {
            if kind(of: field) == .plain(.yesNo), case .bool(let on) = typed { return .box(on) }
            if case .number(let number) = typed, case .plain(.number) = kind(of: field) {
                return .typed(FieldNumbers.text(of: number, grouped: editor?.fieldNumbers?.isGrouped(field) == true))
            }
            return .typed(FieldSummary.of(typed, field: field, in: self, types: types).text)
        }
        if let worked = isReading ? nil : worked(of: shape, field: field) { return .worked(worked) }
        return draft.map { .draft(field.field.name.isEmpty ? liveWords(ofUnnamed: $0) : $0) } ?? (kind(of: field) == .plain(.yesNo) ? .box(false) : .nothing)
    }

    /// What the formula of a field's type comes to on a shape that says something of its own over it; nil where it doesn't.
    public func covered(of shape: ShapeID, field: Resolved.Field) -> String? {
        guard !isReading, let editor, let under = editor.formulas?.covered(of: shape, field.field.name).last(where: { $0.source != .own }) else { return nil }
        return Worked.of(under, kind: kind(of: field), grouped: editor.fieldNumbers?.isGrouped(field) == true) { id in
            editor.shape(inFile: id).flatMap { editor.registry.title(of: $0) }
        }.struckOut
    }
}

extension Worked {
    /// What is struck out beside what stands over it; nil before it has come.
    fileprivate var struckOut: String? {
        switch self {
        case .value(let text): text
        case .box(let on): on ? "yes" : "no"
        case .nothing(let words): words
        case .trouble(let short, _, _): short
        case .coming: nil
        }
    }
}
