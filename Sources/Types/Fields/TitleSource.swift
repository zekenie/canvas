import Canvas
import Formulas
import Foundation

// The title from typed fields: a type's `"$title": {"x-canvas-formula": "make & ' ' & year"}` says what titles a note that is one. It reads
// the note's own typed fields and nothing else (no row, no worked-out field, no other shape), so what it says can be worked out from the
// record alone, and written into the note's title in the step that changes a field. Pure: it reads a chain's resolution (`Resolved`) and
// nothing else, so the writer, the pill's look and the type's own check ask the same question and get the same answer.

/// What titles a note that is of a type: the formula the chain's `title` directive says, over the typed fields it reads.
public struct TitleSource: Equatable, Sendable {
    /// The formula, as the type says it.
    public let formula: FormulaText
    /// The type whose `$title` won (`Resolved.directiveFormulas`).
    public let type: ShapeID
    /// A formula that is one field's name alone: the field, and how its row shows its value.
    let bare: Bare?
    /// The fields it reads, by key: with a value in none of them it says nothing, whatever words of its own it has.
    let reads: [String]
    let tree: FormulaTree
    let names: FormulaNames

    struct Bare: Equatable, Sendable {
        let key: String
        let kind: PlainKind
    }

    /// The directive's name.
    public static let directive = SchemaDirectives.title
    /// What the directive says its formula under: a `$title` is the formula alone.
    public static let keyword = TypeFormulaBook.keyword
    /// Where its formula is kept in a type's schema and in a type's formulas.
    public static let slot = "$" + directive

    /// The plain kind a field of this kind shows its value as when it alone titles; nil for one that can't: a yes or no (a name is never
    /// "yes"), and everything that is not plain (a list, a group, another type's fields, pairs, an either even of two plain kinds, what no
    /// control suits).
    public static func titles(_ kind: FieldKind) -> PlainKind? {
        guard case .plain(let plain) = kind, plain != .yesNo else { return nil }
        return plain
    }

    /// What titles a note of the types `resolved` is of: nil for none, and for a formula that can't be worked out from typed fields.
    public static func of(_ resolved: Resolved) -> TitleSource? {
        guard let said = resolved.directiveFormulas[slot], let formula = said.kept.formula else { return nil }
        if case .success(let source) = make(formula.text, type: said.source, in: resolved) { return source }
        return nil
    }

    /// Why `of` is nil though `type` itself wrote a `$title`; nil when it wrote none (an inherited one is the type that wrote it's), or it works.
    public static func problem(_ resolved: Resolved, writtenBy type: ShapeID) -> TitleSourceProblem? {
        guard let directive = resolved.directives.first(where: { $0.name == Self.directive }), directive.source == type else { return nil }
        guard let said = resolved.directiveFormulas[slot], said.source == type, let formula = said.kept.formula else { return .namesNothing }
        if case .failure(let problem) = make(formula.text, type: type, in: resolved) { return problem }
        return nil
    }

    /// The formula over the fields `resolved` has, or what is wrong with it.
    static func make(_ text: String, type: ShapeID, in resolved: Resolved) -> Result<TitleSource, TitleSourceProblem> {
        let tree: FormulaTree
        do {
            tree = try FormulaTree(reading: text)
        } catch {
            return .failure(.slip(error.message))
        }
        guard tree.queries.isEmpty else { return .failure(.notTyped) }
        let typed = resolved.fields.filter { $0.field.formula == nil && $0.field.draft == nil }
        var reads: [String] = []
        for use in tree.names {
            guard use.place == .shape else { return .failure(.notTyped) }
            guard let field = field(called: use.name, in: resolved.fields) else { return .failure(.noField(use.name)) }
            guard typed.contains(where: { $0.field.name == field.field.name }) else { return .failure(.notTyped) }
            guard FormulaKinds.takes(field.field) else { return .failure(.cannotTitle(field.field.name)) }
            reads.append(field.field.name)
        }
        let values = typed.compactMap { field -> FormulaNames.Value? in
            FormulaKinds.kind(of: field.field).map { FormulaNames.Value(key: field.field.name, label: FieldName.words(of: field.field), kind: $0, giver: field.source) }
        }
        var bare: Bare?
        if tree.names.count == 1, case .name = tree.root.content, let field = field(called: tree.names[0].name, in: resolved.fields) {
            guard let kind = titles(FieldKindReader.kind(of: field.field)) else { return .failure(.cannotTitle(field.field.name)) }
            bare = Bare(key: field.field.name, kind: kind)
        }
        return .success(TitleSource(formula: FormulaText(text), type: type, bare: bare, reads: reads, tree: tree, names: FormulaNames(values: values)))
    }

    /// The field a name of the formula reads, as the language reads a name in a formula that is kept: by the fields' keys, then by what
    /// each is called, each as written and then by its letters and digits.
    private static func field(called name: String, in fields: [Resolved.Field]) -> Resolved.Field? {
        let plain = OwnValues.plain(name)
        func find(_ said: (ChainField) -> String) -> Resolved.Field? {
            fields.first { said($0.field) == name } ?? (plain.isEmpty ? nil : fields.first { OwnValues.plain(said($0.field)) == plain })
        }
        return find(\.name) ?? find(FieldName.words(of:))
    }
}

/// What is wrong with a `$title`, for the words on the type that wrote it.
public enum TitleSourceProblem: Error, Equatable, Sendable {
    /// No formula, or not a string.
    case namesNothing
    /// The formula doesn't read.
    case slip(String)
    /// It reads a name that is no field of the type.
    case noField(String)
    /// It reads a field that is worked out, a row, a query or another shape: a title is made from typed values.
    case notTyped
    /// A field alone titles, and it is not text, a number, a date or a choice.
    case cannotTitle(String)
}
