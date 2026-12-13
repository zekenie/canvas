import Canvas
import Formulas

/// Keeps the names of formulas with what they name (`FormulaIndex.bound`), whoever wrote them: JSON typed in a type's Schema tab, a type
/// made, drawn or pasted, the panel, the model; a shape's own drawn by a script. A step that writes a type's schema or a shape's formulas
/// ends with it, as its last commit (`UndoHistory.finishing`): a row or a title a formula says is held beside it (in the type's `$formulas`, in
/// the shape's `formulas`) by its shape and a value is said by its key, so nothing any of them is called later changes what the formula
/// reads.
///
/// So does a step that gives a formula what it was wrong for want of: one drawn before the arrow that makes its row, or naming
/// a shape nobody had titled yet. A formula the step didn't write is left alone while anything is wrong with it, so one whose shape was
/// deleted goes on naming that, which an undo brings back.
@MainActor
final class FormulaBinder {
    private weak var editor: CanvasEditor?
    /// The types changed in the commit being heard.
    private var changed: Set<ShapeID> = []
    /// The types and the shapes whose formulas the step open now wrote, and whether nobody but an agent did.
    private var written: [ShapeID: Bool] = [:]
    /// Whether all of the step open now is an agent's.
    private var isAgents = true
    /// Those that had a formula with something wrong when they were last bound, or that the answers have said so of since.
    private var wrong: Set<ShapeID> = []
    private var isBinding = false

    init(editor: CanvasEditor) {
        self.editor = editor
        editor.types?.onChange { [weak self] change in if !change.everything { self?.changed.formUnion(change.types) } }
        editor.formulas?.onChange { [weak self] change in self?.noteWrong(in: change) }
    }

    private func noteWrong(in change: FormulaAnswersChange) {
        guard let editor, let types = editor.types, let formulas = editor.formulas else { return }
        for (id, slots) in change.slots where !wrong.contains(id) {
            let isWrong = types.isType(id)
                ? slots.contains { formulas.problem(ofGiver: id, $0) != nil }
                : slots.contains { slot in formulas.answer(of: id, slot).map { $0.source == .own && $0.problem?.kind == .slip } ?? false }
            if isWrong { wrong.insert(id) }
        }
    }

    private struct Finish: Hashable {}

    /// What one shape says of formulas, with each of them bound.
    private enum Bound {
        case schema(String)
        case formulas(ShapeFormulas)
    }

    private func bind() {
        let written = written, isAgents = isAgents
        self.written = [:]
        self.isAgents = true
        guard let editor else { return }
        var changes: [Bool: [(id: ShapeID, bound: Bound)]] = [:]
        for id in wrong.union(written.keys) {
            wrong.remove(id)
            guard let record = editor.shape(inFile: id), let bound = bound(record, isWritten: written[id] != nil), !editor.isReadOnly(inFile: id) else { continue }
            changes[written[id] ?? isAgents, default: []].append((id, bound))
        }
        isBinding = true
        defer { isBinding = false }
        for (byAgent, changes) in changes {
            editor.transact(on: editor.undoHistory.openBoard ?? editor.board) { transaction in
                transaction.byAgent = byAgent
                for change in changes {
                    transaction.update(inFile: change.id) { record in
                        switch change.bound {
                        case .schema(let text): record[TypeSchemaProperty.self] = SchemaText(text)
                        case .formulas(let formulas): record[FormulasProperty.self] = formulas
                        }
                    }
                }
            }
        }
    }

    /// A type's formulas, or a shape's own, as they are kept; nil where they are that already. One with something wrong is put among those to
    /// be tried again, and left as it is where the step didn't write it.
    private func bound(_ record: AnyShapeRecord, isWritten: Bool) -> Bound? {
        guard let formulas = editor?.formulas else { return nil }
        func bound(_ formula: FormulaText, for key: FormulaNamesKey) -> FormulaText {
            let bound = formulas.bound(formula, for: key), isRight = formulas.problem(with: bound, for: key) == nil
            if !isRight { wrong.insert(record.id) }
            return isRight || isWritten ? bound : formula
        }
        if let schema = record[TypeSchemaProperty.self]?.text {
            let text = TypeFormulaBook.text(schema, directives: editor?.formulaTargetSlots ?? []) { bound($0, for: FormulaNamesKey([record.id])) }
            return text == schema ? nil : .schema(text)
        }
        guard let own = record[FormulasProperty.self], let key = formulas.key(of: record) else { return nil }
        let kept = ShapeFormulas(own.bySlot.mapValues { KeptFormula($0.formula.map { bound($0, for: key) }, draft: $0.draft) })
        return kept == own ? nil : .formulas(kept)
    }
}

extension FormulaBinder: EditorService {
    /// Undo, redo and a file put in place bring back formulas as they were kept.
    func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        let changed = changed
        self.changed = []
        if changes.replacedDocument { (written, isAgents, wrong) = ([:], true, []) }
        guard !isBinding, !changes.restoredStep, !changes.replacedDocument, !changes.onlyMoves else { return }
        isAgents = isAgents && changes.byAgent
        for id in changed where editor.types?.schemaText(of: id)?.contains(TypeFormulaBook.keyword) == true {
            written[id] = (written[id] ?? true) && changes.byAgent
        }
        for id in changes.edited where editor.shape(inFile: id)?[FormulasProperty.self] != nil { written[id] = (written[id] ?? true) && changes.byAgent }
        guard !written.isEmpty || !wrong.isEmpty else { return }
        editor.undoHistory.finishing(Finish()) { [weak self] in self?.bind() }
    }
}

extension TypeFormulaBook {
    /// A type's schema with each of its formulas as `change` gives it, the rest of the text as typed: each field's, and each formula
    /// of a directive in `directives` (`$color`), the others (`$title`) being no names' to keep.
    static func text(_ schema: String, directives: Set<String> = [], changing change: (FormulaText) -> FormulaText) -> String {
        guard schema.contains(keyword), let level = ChainLevel(schema: schema) else { return schema }
        let fields = level.fields.reduce(schema) { text, field in
            guard let formula = field.formula else { return text }
            let changed = change(formula)
            return changed == formula ? text : self.text(text, setting: KeptFormula(changed, draft: field.draft), ofField: field.name) ?? text
        }
        return level.directiveFormulas.filter { directives.contains($0.key) }.sorted { $0.key < $1.key }.reduce(fields) { text, directive in
            guard let formula = directive.value.formula else { return text }
            let changed = change(formula)
            return changed == formula ? text : self.text(text, setting: KeptFormula(changed, draft: directive.value.draft), ofDirective: directive.key) ?? text
        }
    }
}
