import Adornments
import Canvas
import CanvasRPC
import Find
import Formulas
import Foundation
import Selection
import Validation

extension PluginID {
    public static let typeFormulas: PluginID = "type-formulas"
}

/// Types' names for Formulas: what a note answers to in a formula, by its types (`FormulaNames`, made once for each list of
/// them): the values its types' fields give it, in the order of its rows, each with its field's label, its kind and the formula
/// of the type whose definition it is, and a row for each relationship row its notes get, with the arrows that declare it, the
/// searches that find its arrows, and the names of what can be at their other end. What is typed on a note is its record's.
/// A shape of no type answers to what is typed on it and nothing else; and a shape that can hold values can hold formulas for them
/// (`formulas`). A plugin value of its own, after Types and Formulas, so a
/// list without Formulas leaves it out. A type's `$formulas`, the shapes its formulas' names mean, is held aside in its schema
/// as `$constraints` is.
///
/// The names of a list change with no commit to the notes that have it: a type's field, its label, its formula or its name, the
/// list of types it builds on, a relationship type's ends or mark (`TypeFormulaNames`).
public struct TypeFormulasPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .typeFormulas }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.typeDirective(TypeFormulaBook.directive)
        registrar.service { TypeFormulaNames(editor: $0) }
        registrar.service { FormulaBinder(editor: $0) }
        registrar.formulaNames(givers: { TypeFormulaNames.givers(in: $0) },
                               key: { TypeFormulaNames.key(of: $0) },
                               names: { key, editor in TypeFormulaNames.names(of: key, in: editor) },
                               // A mention in it is `@` and the name it holds: the record is all that's read, so a rename works nothing out again.
                               typed: { record, key in record[FieldValuesProperty.self]?[key]?.plain() },
                               typedKeys: { OwnValues.typedKeys(of: $0) })
        // A formula fills a value on one shape wherever a value can be typed.
        registrar.forShapes(holding: FieldValuesProperty.self) { $0.optIn(to: FormulasProperty.self) }
        // The pill that says the formula of the answer the keys are on stands right after it, on whatever keeps formulas.
        registrar.forShapes(holding: FormulasProperty.self) { kept in
            kept.shapeParts(named: "FormulaPill") { editor, record in
                guard let place = editor.formulaLight?.pillPlace?(record.id) else { return [] }
                return [ShapePart(id: FormulaPillStop(place.answer), title: place.title, role: .button, rect: place.rect, follows: AnyHashable(place.answer)) { editor in
                    _ = editor.formulaLight?.openPill(of: place.answer) { close in
                        if case .tabbed(let back) = close { editor.focusAdjacentPart(back ? .previous : .next) }
                    }
                }]
            }
        }
    }
}

/// Tells Formulas when the names of a list of types may have changed with no commit to a note that has it. A commit that
/// changes a type (a field, a label, a formula, a name, what it builds on) or the ends or mark of a relationship type says it
/// once, as the commit settles, however many of these it changes.
@MainActor
final class TypeFormulaNames {
    private weak var editor: CanvasEditor?
    private var isTelling = false

    init(editor: CanvasEditor) {
        self.editor = editor
        // Any change to a type: a note's rows are its types' fields and relationship rows, in names.
        editor.types?.onChange { [weak self] change in
            if !change.types.isEmpty || !change.marks.isEmpty || change.everything { self?.namesMayHaveChanged() }
        }
        // A note gaining or losing a row, a row renamed or its ends changed. An arrow drawn between notes changes none.
        editor.relationships?.onChange { [weak self] change in
            if !change.layout.isEmpty || change.rows || change.everything { self?.namesMayHaveChanged() }
        }
        editor.formulas?.onChange { [weak self] change in self?.answersLanded(change) }
    }

    /// Answers landed for some shapes. A property's answer (`$color`) is none of their values.
    private func answersLanded(_ change: FormulaAnswersChange) {
        let moved = Set(change.slots.filter { $0.value.contains { !$0.hasPrefix("$") } }.keys)
        guard !moved.isEmpty else { return }
        editor?.valuesWereWorded(of: moved)
    }

    private func namesMayHaveChanged() {
        guard !isTelling, let editor else { return }
        isTelling = true
        editor.onceSettled { [weak self] in
            self?.isTelling = false
            self?.editor?.formulas?.namesDidChange()
        }
    }

    /// Every type of the file, in an order of their own: the file's is of no matter, and the same types are the same list.
    static func givers(in editor: CanvasEditor) -> [ShapeID] {
        (editor.types?.types ?? []).sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
    }

    /// The types a shape is, in the order it lists them, each once; nil for a type's own note and for a shape kept aside.
    nonisolated static func key(of record: AnyShapeRecord) -> FormulaNamesKey? {
        guard !record.isOpaque, record[TypeSchemaProperty.self] == nil else { return nil }
        var seen: Set<ShapeID> = []
        return FormulaNamesKey((record[IsAProperty.self] ?? []).map(\.shape).filter { seen.insert($0).inserted })
    }

    /// What notes of these types answer to.
    static func names(of key: FormulaNamesKey, in editor: CanvasEditor) -> FormulaNames {
        guard let book = editor.fieldBook else { return FormulaNames() }
        let givers = key.givers
        let values = book.fields(types: givers).fields.map { field in
            FormulaNames.Value(key: field.field.name, label: FieldName.words(of: field.field),
                               kind: FormulaKinds.kind(of: book.kind(of: field)) ?? .any, giver: field.source, formula: field.field.formula)
        }
        var rows: [FormulaNames.Row] = []
        if let relationships = editor.relationships, let types = editor.types {
            for shown in RelationRowNames.of(relationships.rows(for: givers, isType: false), in: types.graph) {
                rows.append(FormulaNames.Row(label: shown.name, declared: shown.row.carriers, searches: searches(of: shown.row, in: relationships.graph),
                                             far: shown.row.others.map { FormulaNamesKey([$0]) }))
            }
        }
        return FormulaNames(title: givers.first.flatMap { editor.types?.name(of: $0) }, values: values, rows: rows, targets: targets(of: key, in: editor))
    }

    /// What the types give the properties that take a formula (`$color`): the formula of the first type that says one, which every
    /// shape of them is given. A directive that no property takes a formula by (`$title`) is no formula the engine works out.
    static func targets(of key: FormulaNamesKey, in editor: CanvasEditor) -> [String: FormulaNames.Target] {
        guard let book = editor.fieldBook else { return [:] }
        let slots = editor.formulaTargetSlots
        var targets: [String: FormulaNames.Target] = [:]
        for (slot, directive) in book.fields(types: key.givers).directiveFormulas where slots.contains(slot) {
            if let formula = directive.kept.formula { targets[slot] = FormulaNames.Target(giver: directive.source, formula: formula) }
        }
        return targets
    }

    /// The arrows of a row: those of its relationship type, or of one built on it that is one itself, that start at the shape
    /// asked about where the row's notes are at the from end, and those that end at it where they are at the to end; a row
    /// on both sides finds both. An arrow lists the relationship type it is of (`is`) and is in a row by that, so each type
    /// that counts for the row is asked for by the arrow's own list, which a type built on one that isn't a relationship type
    /// does not join.
    static func searches(of row: RelationshipRow, in graph: RelationshipGraph) -> [FormulaNames.Row.Search] {
        let counted = graph.types.relationshipTypes.filter { graph.counts($0, as: row.key.type) }.sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
        return RelationshipSide.allCases.filter(row.sides.contains).flatMap { side in
            counted.map { type in
                FormulaNames.Row.Search(query: ":edge-to(#\(type.rawValue.uuidString), is-a):\(side == .from ? "starts-at" : "ends-at")(:scope)",
                                        nearIsStart: side == .from)
            }
        }
    }
}

extension TypeFormulaNames: EditorService {}

extension Registry {
    /// The properties that take a formula under one name, by the slot their formulas fill (`$color`): the directives of a type's
    /// schema that may say one. A property with many slots has none of its own name.
    @MainActor var formulaTargetSlots: Set<String> { Set(namedFormulaTargets.map { type(of: $0).slot }) }

    @MainActor var namedFormulaTargets: [any FormulaTarget] {
        contributions(to: FormulaTargets.self).map(\.value).filter { !type(of: $0).hasManySlots }
    }
}

extension CanvasEditor {
    var formulaTargetSlots: Set<String> { registry.formulaTargetSlots }

    /// Whether shapes of a kind may have a formula of their own in a property's slot: the kind takes one there, and keeps formulas.
    public func keepsFormula(in slot: String, of kind: ShapeKind) -> Bool {
        registry.properties(for: kind).contains(FormulasProperty.key) && formulas?.target(slot, of: kind) != nil
    }

    /// The property a formula given under a name fills, by its slot (`color` is `$color`): one this shape takes a formula for, or, of a type,
    /// one its shapes may, what titles them (`title`) too. Nil for any other name, and where the shape has a value, or the type a field, called so.
    public func formulaProperty(named name: String, on record: AnyShapeRecord) -> String? {
        let plain = OwnValues.plain(name), isType = record[TypeSchemaProperty.self] != nil
        let targets = isType ? registry.namedFormulaTargets : registry.contributions(to: FormulaTargets.self, for: record.kind)
        let target = targets.first { !type(of: $0).hasManySlots && OwnValues.plain(type(of: $0).name) == plain }.map { type(of: $0).slot }
        guard let slot = target ?? (isType && plain == TitleSource.directive ? TitleSource.slot : nil), fieldBook?.hasValue(called: name, on: record) != true else { return nil }
        return slot
    }

    /// What says these shapes' values as text (Find's texts, the first value of their row in the issue list, an arrow's pill) says
    /// them again: they were worked out or written another way with no commit to the shapes.
    func valuesWereWorded(of ids: Set<ShapeID>) {
        service(FindState.self)?.textsDidChange(of: ids)
        service(IssueWalk.self)?.rowTextsDidChange()
        let arrows = ids.filter { id in shape(inFile: id).map { registry.relates($0.kind) } ?? false }
        if !arrows.isEmpty { adornmentsDidChange(for: arrows) }
    }
}
