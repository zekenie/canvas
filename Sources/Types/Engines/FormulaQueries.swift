import Canvas
import CanvasRPC
import Colors
import Formulas
import Queries
import os

/// What formulas came to, as queries read it: under a note's `fieldValues` where nothing is typed, and in a row's `computed`. A query
/// takes the engine's table as it takes up the file, and the standing ones are told which answers moved as they land.
@MainActor
final class FormulaQueries {
    init(editor: CanvasEditor) {
        editor.formulas?.onChange { [weak editor] change in editor?.queries?.shownValuesMoved(change.slots) }
    }

    /// What a shape's formulas came to, by field, and by slot for a property (`$color`), as a script writes the formula: no value of the
    /// shape's is called so, whose values these are tested among.
    nonisolated static func values(of shape: ShapeID, in table: FormulaAnswerTable, name: (ShapeID) -> String?) -> JSONObject {
        var values: JSONObject = [:]
        for (key, answer) in table.values(of: shape) { values[key] = ShownValues.said(answer, title: name) }
        return values
    }

    /// The properties that take a formula, by what a query calls them (`color`) and the name their answers move under (`$color`): a test
    /// of one reads what a formula gave a shape where it holds none.
    static func properties(in registry: Registry) -> [String: String] {
        Dictionary(registry.contributions(to: FormulaTargets.self).map { target in
            let slot = type(of: target.value).slot
            return (String(slot.dropFirst()), slot)
        }, uniquingKeysWith: { first, _ in first })
    }

    /// What a formula gave a shape in the property a query calls `attribute`; nil for none.
    nonisolated static func property(_ attribute: String, of shape: ShapeID, in table: FormulaAnswerTable) -> JSONValue? {
        table.values(of: shape)["$" + attribute]?.json
    }

    /// A shape's formulas as a script writes them, each as its text: what its names mean stands in no row, and nor does one left half
    /// written.
    nonisolated static func written(_ kept: JSONValue) -> JSONValue? {
        guard let formulas = try? kept.decode(ShapeFormulas.self) else { return kept }
        let texts = formulas.bySlot.compactMapValues { $0.formula.map { JSONValue.string($0.text) } }
        return texts.isEmpty ? nil : .object(texts)
    }
}

extension FormulaQueries: EditorService {}

// MARK: :typed-over

/// The file's types with the formulas they give, as a query takes them up.
struct FormulaTypes: QueryFileFact {
    let types: TypesAsValues
    /// The properties a type's formula may give (`$color`).
    let properties: Set<String>

    static func current(in editor: CanvasEditor) -> FormulaTypes {
        FormulaTypes(types: editor.fieldBook?.typesAsValues() ?? TypesAsValues(), properties: editor.formulaTargetSlots)
    }

    /// A type changed. A shape's own list and values are its record's.
    static func revision(in editor: CanvasEditor) -> Int? { editor.types?.chainRevision ?? 0 }
}

/// What `:typed-over` judges a shape by: whether it holds a value, or a formula of its own, where a type of it gives a formula, with
/// `name` in the value so called alone, a property (`color`) among them. Each list of types is resolved once a query.
final class TypedOver: Sendable {
    private let types: FormulaTypes
    private let name: String?
    private let kept = OSAllocatedUnfairLock<[[ShapeID]: [String]]>(initialState: [:])

    init(types: FormulaTypes, name: String?) {
        self.types = types
        self.name = name
    }

    func isTrue(of record: AnyShapeRecord) -> Bool {
        guard let links = record[IsAProperty.self], !links.isEmpty, record[TypeSchemaProperty.self] == nil else { return false }
        let values = record[FieldValuesProperty.self], formulas = record[FormulasProperty.self]
        let color = record.ownColor
        guard values != nil || formulas != nil || color != nil else { return false }
        return filled(by: links.map(\.shape)).contains { key in
            (key == TypeColorDirective.key ? color != nil : values?[key] ?? .null != .null) || formulas?[key]?.formula != nil
        }
    }

    /// The fields these types fill by a formula.
    private func filled(by list: [ShapeID]) -> [String] {
        if let found = kept.withLock({ $0[list] }) { return found }
        let resolved = Chain.resolve(types: list, in: types.types), fields = resolved.fields.map(\.field)
        let properties = resolved.directiveFormulas.filter { types.properties.contains($0.key) && $0.value.kept.formula != nil }.keys.sorted()
        let filled: [String]
        if let name {
            // A value is what a name means before a property is, as in a formula.
            if let field = FormulaDraw.field(called: name, in: fields) {
                filled = field.formula == nil ? [] : [field.name]
            } else {
                filled = properties.filter { OwnValues.plain($0) == OwnValues.plain(name) }
            }
        } else {
            filled = fields.filter { $0.formula != nil }.map(\.name) + properties
        }
        kept.withLock { $0[list] = filled }
        return filled
    }
}
