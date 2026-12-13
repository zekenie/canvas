import Canvas
import CanvasRPC
import Colors
import Formulas

// What is wrong with how a type's JSON says its formulas, in the voice of the schema warnings: a formula where its field takes
// none, and a field written again without the formula the type it builds on gives it. Pure over the field book, as the check of
// a `$title` is (and the book of colors, for what a color's formula says one is), so a run's reading and the committed file say the same. A formula that isn't text is the meta-schema's
// (`SchemaReadings`), and a slip in a formula's own words is the engine's.

@MainActor
enum FormulaIssues {
    /// The warnings a type's own definitions earn: each field it defines (its definition is the one that wins for it) that says a
    /// formula and takes none, then each that says none where the definition it stands in for says one, then what its color's formula says
    /// is a color and the file has none of.
    static func warnings(of type: ShapeID, in resolved: Resolved, book: FieldBook, colors: ColorBook?) -> [String] {
        var said: [String] = []
        for field in resolved.fields where field.source == type {
            let schema = field.field.schema
            let writesOne = schema[TypeFormulaBook.keyword]?.string != nil || schema[TypeFormulaBook.draftKeyword]?.string != nil
            if writesOne, !FormulaKinds.takes(field.field) {
                said.append(FieldCheckWords.noFormula(FieldName.words(of: field.field)))
            } else if field.field.formula == nil, let giver = giver(of: field.field.name, among: resolved.order.dropFirst(), book: book),
                      FormulaKinds.takes(field.field) {
                said.append(FieldCheckWords.formulaDropped(FieldName.words(of: field.field), by: book.name(of: giver) ?? TypesStyle.untitledType))
            }
        }
        if let directive = resolved.directiveFormulas[TypeColorDirective.key], directive.source == type, let formula = directive.kept.formula {
            said += (colors?.lackingColors(in: formula.text) ?? []).map(ColorBook.lacks)
        }
        return said
    }

    /// The type whose definition the field would have if this type wrote none, where that definition says a formula. One further up
    /// that says a formula the nearest has dropped is that type's to say.
    private static func giver(of name: String, among types: ArraySlice<ShapeID>, book: FieldBook) -> ShapeID? {
        for type in types {
            if let field = book.level(of: type)?.fields.first(where: { $0.name == name }) { return field.formula == nil ? nil : type }
        }
        return nil
    }
}

extension FieldCheckWords {
    /// A field that says a formula and is of a kind that takes none.
    static func noFormula(_ field: String) -> String { "“\(field)” has a formula, and a field of its kind takes none." }

    /// A field written again with no formula where a type it builds on gives it one.
    static func formulaDropped(_ field: String, by type: String) -> String {
        "\(field) is worked out by \(type); this type’s own definition has none."
    }
}
