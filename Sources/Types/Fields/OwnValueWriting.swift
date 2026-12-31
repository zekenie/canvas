import Canvas
import CanvasRPC
import Colors
import Formulas
import Foundation
import Titles

// Writing what one shape says of its own: a value typed over its type's formula, a formula for it alone, a value no type names, and what
// that is called. `FieldWriter` is the door for all of it, so each is one `update` in one step.

/// What a shape holds of its own under one name: what is typed, which shows, and a formula (or one left half written), which shows
/// where nothing is typed and waits under what is. Of the shape's color (`$color`) what is typed is the color it was given by hand.
public struct HeldValue: Equatable, Sendable {
    public var typed: JSONValue?
    public var formula: KeptFormula?

    public init(typed: JSONValue? = nil, formula: KeptFormula? = nil) {
        self.typed = typed
        self.formula = formula
    }
}

extension FieldWriter {
    /// The steps of what is written here, where no card names one.
    enum OwnStep {
        static let useFormula = "Use Formula"
        static let rename = "Rename Value"
    }

    /// What the shape holds of its own under a name: nothing typed and no formula for one it doesn't have.
    public func held(_ key: String, of shape: ShapeID) -> HeldValue {
        editor?.shape(inFile: shape).map { Self.held(key, of: $0) } ?? HeldValue()
    }

    private static func held(_ key: String, of record: AnyShapeRecord) -> HeldValue {
        let typed = key == TypeColorDirective.key ? record.ownColor.map { JSONValue.string($0.text) } : record[FieldValuesProperty.self]?[key]
        return HeldValue(typed: typed, formula: record[FormulasProperty.self]?[key])
    }

    /// Makes what shapes hold of their own under a name exactly this, each its own, all in one commit: what a field writes as it is typed
    /// in, and what it puts back. Under no name (`""`: a value that has none yet) a draft alone is kept. `named` is the step's name
    /// where no card holds it, `Change Cost` for nil. `isRun`: it is one of the writes a value is typed in with, which are one step. True
    /// once it stands.
    @discardableResult
    public func put(_ held: [ShapeID: HeldValue], as key: String, step: FieldWriteStep = .ownRun, named name: String? = nil, isRun: Bool = false) -> Bool {
        guard let first = held.keys.first else { return false }
        let run = isRun && held.count == 1 ? FieldRunKey(shape: first, field: key) : nil
        return write(Array(held.keys), step, named: name ?? stepName(of: key, on: first), run: run, slot: key) { id, record in
            if let held = held[id] { Self.put(held, as: key, in: &record) }
        }
    }

    /// Gives one shape's value a formula of its own, which takes the place of what was typed there; nil takes the formula away and
    /// leaves what is typed. It is kept as what it names, however those are called later (`FormulaIndex.bound`).
    @discardableResult
    public func setFormula(_ formula: FormulaText?, of shape: ShapeID, _ key: String, step: FieldWriteStep = .ownRun) -> Bool {
        let held = formula.map { HeldValue(formula: KeptFormula(bound($0, on: shape))) } ?? HeldValue(typed: self.held(key, of: shape).typed)
        return put([shape: held], as: key, step: step, named: FieldDefiner.Step.changeFormula, isRun: true)
    }

    /// Takes away everything these shapes say of their own under a name, so that what their type's formula comes to shows.
    @discardableResult
    public func useFormula(ofTypeFor key: String, on shapes: [ShapeID], step: FieldWriteStep = .ownRun) -> Bool {
        put(Dictionary(shapes.map { ($0, HeldValue()) }, uniquingKeysWith: { first, _ in first }), as: key, step: step, named: OwnStep.useFormula)
    }

    /// Makes what these shapes say of their own, what they are called and what a type says of its fields what these records of them say: how a
    /// change made to be looked at is taken back.
    @discardableResult
    public func putBack(_ records: [AnyShapeRecord], step: FieldWriteStep = .ownRun) -> Bool {
        guard let first = records.first else { return false }
        let was = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return write(records.map(\.id), step, named: stepName(of: "", on: first.id)) { id, record in
            guard let was = was[id] else { return }
            record[FieldValuesProperty.self] = was[FieldValuesProperty.self]
            record[FormulasProperty.self] = was[FormulasProperty.self]
            record[FieldOrderProperty.self] = was[FieldOrderProperty.self]
            record[TypeSchemaProperty.self] = was[TypeSchemaProperty.self]
            record[TitleProperty.self] = was[TitleProperty.self]
        }
    }

    /// A formula as the shape keeps it: what it names by the shape or the key it means.
    public func bound(_ formula: FormulaText, on shape: ShapeID) -> FormulaText {
        guard let formulas = editor?.formulas, let record = editor?.shape(inFile: shape) else { return formula }
        return formulas.bound(formula, for: formulas.key(of: record))
    }

    /// Gives a shape a value under a name it has none under yet, after its others, and answers the key it is kept under. Nil, and
    /// nothing written, for a name it can't have (`FieldBook.problem(withName:on:)`) and for a shape that can't change.
    @discardableResult
    public func addValue(_ held: HeldValue, named name: String, to shape: ShapeID, step: FieldWriteStep = .ownRun) -> String? {
        guard let record = editor?.shape(inFile: shape), let key = SchemaFields.key(forName: name),
              editor?.fieldBook?.problem(withName: name, on: record) == nil else { return nil }
        return put([shape: held], as: key, step: step, named: FieldName.stepName("Add", FieldName.words(ofKey: key))) ? key : nil
    }

    /// Gives a value that has no name yet (`""`) its name: what it was left as is a formula after `=`, kept as one where it reads, else a
    /// value, as it looks (a number, a day, words). Answers the key it is kept under, after the others; nil, and nothing written, where there is
    /// none, for a name it can't have and for a shape that can't change.
    @discardableResult
    public func nameValue(_ name: String, of shape: ShapeID, step: FieldWriteStep = .ownRun) -> String? {
        guard let editor, let record = editor.shape(inFile: shape), let text = record[FormulasProperty.self]?[""]?.draft,
              let key = SchemaFields.key(forName: name), editor.fieldBook?.problem(withName: name, on: record) == nil else { return nil }
        let isFormula = FormulaEntry.isFormula(text)
        let held = entered(NewValueLine.Reading(name: name, text: isFormula ? FormulaEntry.text(text) : text, isFormula: isFormula), on: record)
        return write([shape], step, named: FieldName.stepName("Add", FieldName.words(ofKey: key))) { _, record in
            Self.put(HeldValue(), as: "", in: &record)
            Self.put(held, as: key, in: &record)
        } ? key : nil
    }

    // MARK: A name changed

    /// Calls a value of a shape's own something else: the value, its formula and its place among the others go with the name, and every
    /// formula of the file that reads it off this shape says the new one. Answers the key it is kept under now; nil, and nothing
    /// written, for a name it can't have, a value that isn't the shape's own, and a shape that can't change.
    @discardableResult
    public func renameValue(_ key: String, to name: String, of shape: ShapeID, step: FieldWriteStep = .ownRun) -> String? {
        rename(key, to: name, of: [shape], step) { formula, words, owner in formula.renamed(.value(of: shape, from: key, to: words, isIts: owner.id == shape)) }
    }

    /// The same for each of these shapes that has the value of its own, and for every formula that reads it off whatever shapes it finds:
    /// what is offered once one of them goes by a new name.
    @discardableResult
    public func renameValue(_ key: String, to name: String, onAll shapes: some Sequence<ShapeID>, step: FieldWriteStep = .ownRun) -> String? {
        guard let formulas = editor?.formulas else { return rename(key, to: name, of: Array(shapes), step) { formula, _, _ in formula } }
        return rename(key, to: name, of: Array(shapes), step) { formula, words, owner in
            formulas.renamingOwn(formula, from: key, to: words, for: owner[TypeSchemaProperty.self] == nil ? formulas.key(of: owner) : FormulaNamesKey([owner.id]))
        }
    }

    private func rename(_ key: String, to name: String, of shapes: [ShapeID], _ step: FieldWriteStep,
                        respelling respelled: (FormulaText, _ words: String, _ owner: AnyShapeRecord) -> FormulaText) -> String? {
        guard let editor, let book = editor.fieldBook, let new = SchemaFields.key(forName: name), new != key else { return nil }
        if !shapes.isEmpty, shapes.allSatisfy({ editor.isReadOnly(inFile: $0) }) {
            editor.refuseChanges(to: Set(shapes))
            return nil
        }
        let renamed = shapes.filter { id in
            guard let record = editor.shape(inFile: id), !editor.isReadOnly(inFile: id) else { return false }
            return OwnValues.keys(of: record, given: book.fields(of: record)).contains(key) && book.problem(withName: name, on: record, besides: key) == nil
        }
        guard !renamed.isEmpty else { return nil }
        let moved = Set(renamed), words = FieldName.words(ofKey: new)
        var respelt: [ShapeID: (formulas: ShapeFormulas?, schema: String?)] = [:]
        for board in editor.file.everyBoard {
            for record in editor.file[board].shapes where !editor.isReadOnly(inFile: record.id) {
                let was = record[FormulasProperty.self], schema = record[TypeSchemaProperty.self]?.text
                let formulas = was.map { was in
                    ShapeFormulas(was.bySlot.mapValues { kept in KeptFormula(kept.formula.map { respelled($0, words, record) }, draft: kept.draft) })
                }
                let text = schema.map { TypeFormulaBook.text($0, directives: editor.formulaTargetSlots) { respelled($0, words, record) } }
                if formulas != was || text != schema { respelt[record.id] = (formulas, text) }
            }
        }
        let others = respelt.keys.filter { !moved.contains($0) }
        let isWritten = write(renamed + others, step, named: OwnStep.rename) { id, record in
            if let spelt = respelt[id] {
                record[FormulasProperty.self] = spelt.formulas
                if let schema = spelt.schema, schema != record[TypeSchemaProperty.self]?.text { record[TypeSchemaProperty.self] = SchemaText(schema) }
            }
            guard moved.contains(id) else { return }
            let held = HeldValue(typed: record[FieldValuesProperty.self]?[key], formula: record[FormulasProperty.self]?[key])
            let order = OwnValues.keys(of: record, given: book.fields(of: record))
            Self.put(HeldValue(), as: key, in: &record)
            Self.put(held, as: new, in: &record)
            if order.count > 1 { record[FieldOrderProperty.self] = OwnValues.renaming(key, to: new, in: order, kept: record[FieldOrderProperty.self]) }
        }
        return isWritten ? new : nil
    }

    private func write(_ shapes: [ShapeID], _ step: FieldWriteStep, named name: String, run: FieldRunKey? = nil, slot: String? = nil,
                       _ change: (ShapeID, inout AnyShapeRecord) -> Void) -> Bool {
        switch step {
        case .ownRun: write(shapes, name: name, key: run.map { AnyHashable($0) }, slot: slot, change)
        case .card(let card): write(shapes, name: nil, key: card, slot: slot, change)
        }
    }

    private static func put(_ held: HeldValue, as key: String, in record: inout AnyShapeRecord) {
        if key == TypeColorDirective.key {
            record[ColorProperty.self] = held.typed?.stringValue.flatMap { ShapeColor($0) }
        } else if !key.isEmpty, SchemaDirectives.isField(key) {
            let values = (record[FieldValuesProperty.self] ?? FieldValues()).setting(held.typed, at: FieldPath(field: key))
            record[FieldValuesProperty.self] = values.isEmpty ? nil : values
        }
        var formulas = record[FormulasProperty.self] ?? ShapeFormulas()
        formulas[key] = held.formula
        record[FormulasProperty.self] = formulas.isEmpty ? nil : formulas
    }
}

extension FieldBook {
    /// Why a value of the shape can't be called this, as the app says it: it has one called so, the name is a word of formulas, which
    /// nothing could read a value by, or it has no letter or digit in it. Nil for a name that can be. `key`
    /// is the value that is being given the name, whose own it is.
    public func problem(withName name: String, on record: AnyShapeRecord, besides key: String? = nil) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, SchemaFields.key(forName: name) == nil { return FieldWords.needsALetter }
        if FormulaText.isWord(name) { return FieldWords.isAWordOfFormulas(name) }
        return hasValue(called: name, on: record, besides: key) ? FieldWords.hasAlready(name) : nil
    }

    /// Whether a value of the shape, or a field of the type, goes by this name, by its key or by what it is called.
    func hasValue(called name: String, on record: AnyShapeRecord, besides key: String? = nil) -> Bool {
        let plain = OwnValues.plain(name)
        return all(of: record).contains {
            $0.field.name != key && (OwnValues.plain($0.field.name) == plain || OwnValues.plain(FieldName.words(of: $0.field)) == plain)
        }
    }
}
