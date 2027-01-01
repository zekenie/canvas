import Canvas
import CanvasRPC
import Formulas
import Foundation
import Titles

// The title from a field, as a rule over values: a note's real title is a copy of one field's value as
// the row shows it, kept in step while it still matches. Pure; holds no state, so the writer, `/is-a`
// and the pill's look all read one rule.

/// What a title does when a value changes. The locale is the one the row shows in.
public enum FieldTitling {
    /// What the formula says the title is, worked out from the note's typed values alone, on one line (`TitleProperty.folded`); nil when it
    /// comes to nothing, to a list or a shape, and where none of the fields it reads has a value (`'#' & number` is no title of an order
    /// with no number). A formula that is one field's name shows the value as its row does. A day says its year, whatever year it is: what
    /// the same values say next year is the same.
    public static func shown(_ values: FieldValues, _ source: TitleSource, locale: Locale = .autoupdatingCurrent) -> String? {
        if let bare = source.bare {
            guard let value = values.value(at: FieldPath(field: bare.key)) else { return nil }
            switch value {
            case .array, .object, .null: return nil
            default: return TitleProperty.folded(FieldText.shown(value, as: bare.kind, locale: locale))
            }
        }
        guard source.reads.isEmpty || source.reads.contains(where: { values.value(at: FieldPath(field: $0)) != nil }) else { return nil }
        let world = TitleWorld(values: values.plain(), names: source.names)
        guard let answer = try? evaluator.evaluate(source.formula, reading: source.tree, for: TitleWorld.shape, in: world).value else { return nil }
        switch answer {
        case .text(let text): return TitleProperty.folded(text)
        case .number, .yes, .day: return TitleProperty.folded(answer.shown())
        case .blank, .shape, .list, .group: return nil
        }
    }

    private static let evaluator = FormulaEvaluator()

    /// Whether text can be a title: 80 code points or fewer (`TitleProperty.maxLength`, counted as
    /// Validation counts).
    public static func fits(_ text: String) -> Bool {
        text.unicodeScalars.count <= TitleProperty.maxLength
    }

    /// The title to hold after the values went from `old` to `new`, given the title held now (folded, nil
    /// for none). nil: leave it. `.some(nil)`: take it off. `.some(text)`: write it.
    ///
    /// 1. What the formula says did not change: leave (a write to another field never titles).
    /// 2. No title held: the new title, if there is one and it fits.
    /// 3. The title held is what the old values said: the new one if it fits, else take the title off, so
    ///    a title never outlives the values it was made from.
    /// 4. Anything else is a title set by hand: leave.
    public static func retitle(held: String?, old: FieldValues, new: FieldValues, _ source: TitleSource, locale: Locale = .autoupdatingCurrent) -> String?? {
        let before = shown(old, source, locale: locale), after = shown(new, source, locale: locale)
        guard before != after else { return nil }
        let next = after.flatMap { fits($0) ? $0 : nil }
        guard let held else {
            guard let next else { return nil }
            return .some(next)
        }
        guard held == before else { return nil }
        return .some(next)
    }

    /// For a note with no title: what the values say, if that can be a title.
    public static func firstTitle(values: FieldValues, _ source: TitleSource, locale: Locale = .autoupdatingCurrent) -> String? {
        shown(values, source, locale: locale).flatMap { fits($0) ? $0 : nil }
    }
}

/// What a title's formula is worked out over: one note's typed values, under the names of the fields it reads, and nothing else (no row,
/// no list, no query, no title of another shape).
final class TitleWorld: FormulaWorld {
    /// The note.
    static let shape = ShapeID(UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2)))

    private let values: FieldValues
    private let names: FormulaNames

    init(values: FieldValues, names: FormulaNames) {
        self.values = values
        self.names = names
    }

    var today: FormulaDay { FormulaDay(Date(), in: .autoupdatingCurrent) }

    func subjects(_ shapes: [ShapeID]) throws(FormulaHalt) -> [FormulaSubject?] { shapes.map { _ in FormulaSubject(names: names) } }

    func names(for key: FormulaNamesKey) throws(FormulaHalt) -> FormulaNames { names }

    func values(in slot: String, of shapes: [ShapeID]) throws(FormulaHalt) -> [FormulaValue] {
        shapes.map { _ in values.value(at: FieldPath(field: slot)).map { FormulaValue($0) } ?? .blank }
    }

    func items(_ list: FormulaList, of shapes: [ShapeID]) throws(FormulaHalt) -> [[FormulaItem]] { shapes.map { _ in [] } }

    func found(by query: String, names: [String: ShapeID], for shape: ShapeID?) throws(FormulaHalt) -> [ShapeID] { [] }

    func titles(of shapes: [ShapeID]) throws(FormulaHalt) -> [String?] { shapes.map { _ in nil } }

    func isValueSomewhere(_ name: String) throws(FormulaHalt) -> Bool { names.values.contains { $0.key == name || $0.label == name } }
}
