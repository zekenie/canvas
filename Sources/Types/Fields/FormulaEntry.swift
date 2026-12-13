import Canvas
import CanvasRPC
import Formulas
import Foundation

// What a person types where a formula goes, and what it writes: one that reads is kept, bound as it is kept, and takes a typed value's
// place; one that doesn't is kept as a draft beside the last that did; emptied, it leaves what there was when typing began, and only Return
// takes a formula away. Every place a formula is typed in writes by this.

/// What a person typed where a formula goes, read.
@MainActor
public enum FormulaEntry {
    /// The text after a leading `=`, with the space round it taken off.
    public nonisolated static func text(_ typed: String) -> String {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("=") { text.removeFirst() }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether what was typed in a value's place is a formula: it starts with `=`.
    public nonisolated static func isFormula(_ typed: String) -> Bool {
        typed.drop { $0.isWhitespace }.first == "="
    }

    /// The number a text typed as a formula is, where it is one and nothing else: a value like any other, however it was begun.
    public nonisolated static func number(_ text: String) -> Double? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.allSatisfy({ $0.isASCII && $0.isNumber || $0 == "." || $0 == "-" }) else { return nil }
        return Double(text)
    }

    /// A formula's text as it is said where a value could stand, after its `=`: what a value with no name yet is kept by.
    public nonisolated static func said(_ text: String) -> String { "= " + text }

    /// What was typed as the formula it is, over what was kept: with the shapes the names of that mean, so a title two shapes have goes on
    /// being the one it was.
    public static func formula(_ text: String, over old: KeptFormula?, for names: FormulaNamesKey?, in formulas: FormulaIndex) -> FormulaText {
        guard let shown = old?.formula.map({ formulas.worded($0, for: names) }) else { return FormulaText(text, order: .labelsFirst) }
        return FormulaText(text, names: shown.names, order: shown.order)
    }

    /// What is kept for a text typed in a formula's place, over what was kept: the formula, where it reads, bound as it is kept
    /// for the shapes of `names`; else the one before it, with the text beside it as a draft. The words of the one that is kept are that
    /// one.
    public static func kept(_ text: String, over old: KeptFormula?, for names: FormulaNamesKey?, in formulas: FormulaIndex) -> KeptFormula {
        if let formula = old?.formula, formulas.worded(formula, for: names).text == text { return KeptFormula(formula) }
        let formula = formula(text, over: old, for: names, in: formulas)
        guard let names, formulas.problem(with: formula, for: names) != nil else {
            return KeptFormula(formulas.bound(formula, for: names))
        }
        return KeptFormula(old?.formula, draft: text)
    }
}

extension FieldWriter {
    /// Writes what is typed as the formula of a value of one shape's own: one that reads takes a typed value's place, one that doesn't
    /// is kept beside the last that did. Emptied, or typed back to what it was, it puts back `before`, what the value held when typing
    /// began (what it holds now for nil), unless it was emptied and Return pressed (`isDone`), which takes the formula away. A number and
    /// nothing else is the value, once it is done, with the formula there was still under it. For the slot of a property that takes a formula
    /// (`$color`) it is that property's, and what the shape was given by hand gives way to it. True once it stands.
    @discardableResult
    public func writeOwnFormula(_ typed: String, ofValue key: String, on shape: ShapeID, isDone: Bool, before: HeldValue? = nil,
                                step: FieldWriteStep = .ownRun) -> Bool {
        guard let formulas = editor?.formulas, let record = editor?.shape(inFile: shape) else { return false }
        let current = held(key, of: shape), text = FormulaEntry.text(typed)
        var result = before ?? current
        if text.isEmpty {
            if isDone { result.formula = nil }
        } else if isDone, SchemaDirectives.isField(key), let number = FormulaEntry.number(text) {
            result.typed = .number(number)
        } else {
            let kept = FormulaEntry.kept(text, over: current.formula ?? before?.formula, for: formulas.key(of: record), in: formulas)
            if kept != before?.formula { result = HeldValue(typed: kept.draft == nil ? nil : result.typed, formula: kept) }
        }
        return put([shape: result], as: key, step: step, named: FieldDefiner.Step.changeFormula, isRun: true)
    }
}

/// What a type's own definition says of a field's formula as it begins to be typed: the formula and any draft, and the field's kind, which
/// its first formula may change.
public struct FieldBefore: Equatable, Sendable {
    public let kept: KeptFormula
    let kind: DefinedKind?
}

extension FieldDefiner {
    public func before(ofField key: String, in type: ShapeID) -> FieldBefore {
        FieldBefore(kept: formula(ofField: key, in: type), kind: fields(of: type).first { $0.key == key }?.kind)
    }

    /// The same for the formula of a type's field, which every shape of the type is filled by. A field's first takes the kind it most
    /// likely comes to, where the field is of the kind each starts as (Text), in the one step; `before`, the field as it was when typing
    /// began (as it is now for nil), is what it is emptied back to, its kind too.
    @discardableResult
    public func writeFormula(_ typed: String, ofField key: String, in type: ShapeID, isDone: Bool, before: FieldBefore? = nil, joining card: AnyHashable? = nil) -> Bool {
        guard let editor, let formulas = editor.formulas else { return false }
        let held = formula(ofField: key, in: type), text = FormulaEntry.text(typed), names = FormulaNamesKey([type])
        guard !text.isEmpty else {
            if isDone { return setFormula(KeptFormula(), ofField: key, in: type, joining: card) }
            guard let before, let kind = before.kind, held.formula != nil, before.kept.formula == nil else {
                return setFormula(before?.kept ?? held, ofField: key, in: type, joining: card)
            }
            return inOneStep(joining: card, in: editor) {
                defer { changeKind(of: key, to: kind, in: type, joining: card) }
                return setFormula(before.kept, ofField: key, in: type, joining: card)
            }
        }
        var kept = FormulaEntry.kept(text, over: held, for: names, in: formulas)
        // What titles a type's notes reads their typed fields alone: one that reads more is left as it is typed, beside the last that didn't.
        if key == TitleSource.slot, kept.draft == nil, let formula = kept.formula, let fields = editor.fieldBook?.fields(types: [type]),
           case .failure = TitleSource.make(formula.text, type: type, in: fields) { kept = KeptFormula(held.formula, draft: text) }
        guard held.formula == nil, let formula = kept.formula, fields(of: type).first(where: { $0.key == key })?.kind == .text,
              let kind = DefinedKind(formulas.likelyKind(of: formula, for: names)), kind != .text else {
            return setFormula(kept, ofField: key, in: type, joining: card)
        }
        return inOneStep(joining: card, in: editor) {
            changeKind(of: key, to: kind, in: type, joining: card)
            return setFormula(kept, ofField: key, in: type, joining: card)
        }
    }

    /// Two writes as one step: the card's, where there is one (a group would close the step the card holds), else a group of their own.
    private func inOneStep(joining card: AnyHashable?, in editor: CanvasEditor, _ writes: () -> Bool) -> Bool {
        card == nil ? editor.undoHistory.group(Step.changeFormula, writes) : writes()
    }
}

extension DefinedKind {
    /// The kind of field that holds what a formula likely comes to; nil where nothing tells, and the field is left the kind each starts as
    /// (Text).
    public init?(_ kind: FormulaKind?) {
        switch kind {
        case .number?: self = .number
        case .day?: self = .date
        case .yesNo?: self = .yesNo
        case .text?, .choice?, .any?, nil: return nil
        }
    }
}
