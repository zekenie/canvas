import Canvas
import CanvasRPC
import Formulas
import Foundation

/// Which fields take a formula, and what a formula in one comes to: a field that is text, a number, a date, yes or no, or a choice
/// (a plain kind), and none that holds several values or fields of its own. On any other kind the keyword does nothing.
public enum FormulaKinds {
    /// Whether a field of this kind takes a formula.
    public static func takes(_ kind: FieldKind) -> Bool {
        if case .plain = kind { true } else { false }
    }

    /// Whether the field takes one, as its schema makes it.
    public static func takes(_ field: ChainField) -> Bool { takes(FieldKindReader.kind(of: field)) }

    /// What a formula in the field must come to, as the engine says it; nil for a field that takes none.
    public static func kind(of field: ChainField) -> FormulaKind? { kind(of: FieldKindReader.kind(of: field)) }

    /// The same for a kind a field has.
    public static func kind(of kind: FieldKind) -> FormulaKind? {
        guard case .plain(let plain) = kind else { return nil }
        switch plain {
        case .text: return .text
        case .number: return .number
        case .date, .dateTime: return .day
        case .yesNo: return .yesNo
        case .choice(let options): return .choice(options.map(choice))
        }
    }

    /// A choice as a formula says it: words stay words, whatever they look like.
    private static func choice(_ option: FieldOption) -> FormulaValue {
        if case .string(let text) = option.value { return .text(text) }
        return FormulaValue(option.value)
    }

    /// The formula and the draft a field's schema says, where its kind takes them; nil for the others, and for text of nothing
    /// but spaces.
    static func written(in schema: SchemaValue, holdsItself: Bool) -> (text: String?, draft: String?) {
        guard schema[TypeFormulaBook.keyword] != nil || schema[TypeFormulaBook.draftKeyword] != nil,
              takes(ChainField(name: "", schema: schema, holdsItself: holdsItself)) else { return (nil, nil) }
        func said(_ keyword: String) -> String? {
            schema[keyword]?.string.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 }
        }
        return (said(TypeFormulaBook.keyword), said(TypeFormulaBook.draftKeyword))
    }
}
