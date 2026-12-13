import Canvas
import Draw
import Formulas
import Foundation
import Observation
import Types

// A type's rules with a formula, which the engine that works formulas out keeps like any other of the type's: a check of each shape
// of it (`FormulaNames.Check`), which fills nothing. No model is asked of one, and no verdict is kept here: what a rule came to is the
// engine's answer, read as it is asked (`RuleChecks`), and follows the board with no pass of the checks'.

/// Rules with a formula, as a plugin: what the engine checks shapes by, the names the formulas are kept with, `rules:` in
/// `canvas draw`, and the formula the model writes for a sentence that needs no judging (where `FormulaWordsPlugin` is there to ask it).
/// After LanguageRules, whose rules they are, Formulas, which works them out, and the draw engine; a list without
/// it keeps a rule's formula in the type and checks nothing by it. What the model is told of a rule is the product's
/// (`Shipped/ask-rule-calc.txt`), which only the product's executables have; a test passes words of its own (`init(prompt:)`).
public struct RuleFormulasPlugin: ListedPlugin {
    let prompt: String?

    public init() { prompt = ShippedText.named(Self.promptFile) }

    public init(prompt: String) { self.prompt = prompt }

    /// The product's file this plugin reads (`Shipped/<name>.txt`).
    public nonisolated static let promptFile = "ask-rule-calc"

    public var id: PluginID { "rule-formulas" }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.formulaChecks { key, editor in RuleFormulas.checks(for: key, in: editor) }
        registrar.service { RuleFormulas(editor: $0) }
        let prompt = prompt
        registrar.service { RuleFormulaWriter(prompt: prompt, editor: $0) }
        registrar.drawAttribute(RuleDraw.attribute, writing: TypeSchemaProperty.key, schema: RuleDraw.schema,
                                describes: "what must be true of a type's shapes, and the formula that checks it") { value, context throws(DrawError) in
            try RuleDraw.written(value, context)
        }
        registrar.drawLateReports(members: [RuleDraw.attribute], applies: { drawn, editor in RuleDraw.applies(to: drawn, in: editor) },
                                  { shapes, editor in RuleDraw.reports(of: shapes, in: editor) })
    }
}

/// Keeps the engine told of the types' rules: that a type's formulas changed, which changes no field of it; and the names a formula is
/// kept with (`FormulaIndex.bound`), whoever wrote it, put in as the step that wrote it ends. Tells the checks (`RuleChecks`) what the
/// answers moved, and reads what a formula looked at on a shape, for the panel.
@MainActor
@Observable
public final class RuleFormulas {
    @ObservationIgnored weak var editor: CanvasEditor?
    /// Each type's rules with a formula as last heard: what the engine checks by, and what it keeps each under.
    @ObservationIgnored private var kept: [ShapeID: [Rule]] = [:]
    /// The types whose rules the step open now wrote, and whether nobody but an agent did; and those with a formula that had something
    /// wrong when it was last bound, tried again as a step ends, since what it names may be there by then.
    @ObservationIgnored private var written: [ShapeID: Bool] = [:]
    @ObservationIgnored private var wrong: Set<ShapeID> = []
    @ObservationIgnored private var isBinding = false
    /// What each rule's formula read on the shape last asked about, until an answer moves.
    private var read: (shape: ShapeID, groups: [RuleShownGroup])?
    @ObservationIgnored private var reading: (shape: ShapeID, task: Task<Void, Never>)?
    /// How many times answers have landed, for what shows something wrong with a formula.
    private var landings = 0

    init(editor: CanvasEditor) {
        self.editor = editor
        for type in editor.types?.types ?? [] { kept[type] = Self.worked(of: type, in: editor) }
        editor.types?.onHeldChange { [weak self] change in self?.heard(change.held) }
        editor.types?.onChange { [weak self] change in
            guard let self, let editor = self.editor else { return }
            heard(change.everything ? (editor.types?.types ?? []).union(kept.keys) : change.types)
        }
        editor.formulas?.onChange { [weak self] change in self?.answersMoved(change) }
    }

    // MARK: For the engine

    /// What a rule is kept under by the engine, after which its words say which it is.
    static let slot = "$rule:"
    /// The slot of a rule's formula.
    public static func slot(of rule: Rule) -> String { slot + rule.key }

    /// The rules with a formula that shapes of these types are checked by: those of every type along their chain.
    static func checks(for key: FormulaNamesKey, in editor: CanvasEditor) -> [FormulaNames.Check] {
        guard let types = editor.types else { return [] }
        return types.graph.chained(key.givers).sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }.flatMap { type in
            (editor.ruleChecks?.rules(ofType: type) ?? []).compactMap { rule in
                rule.formula.map { FormulaNames.Check(slot: slot(of: rule), giver: type, formula: $0, refusal: RulesStyle.yesOrNo) }
            }
        }
    }

    private static func worked(of type: ShapeID, in editor: CanvasEditor) -> [Rule]? {
        let found = RuleBook.rules(of: type, in: editor).filter { $0.formula != nil }.map(\.withoutDraft)
        return found.isEmpty ? nil : found
    }

    // MARK: Hearing

    private func heard(_ types: Set<ShapeID>) {
        guard let editor else { return }
        var moved: Set<ShapeID> = []
        for type in types {
            let now = Self.worked(of: type, in: editor)
            guard now != kept[type] else { continue }
            kept[type] = now
            moved.insert(type)
            if now != nil { written[type] = written[type] ?? true }
        }
        // A type's fields and its name are the names' own to tell; its rules are not.
        guard !moved.isEmpty else { return }
        editor.onceSettled { [weak editor] in
            guard let editor else { return }
            editor.formulas?.namesDidChange()
            // Where nothing lands later, nothing says so again: what they come to is asked now.
            editor.ruleChecks?.say(of: moved.reduce(into: []) { $0.formUnion(editor.types?.allInstances(of: $1) ?? []) })
        }
    }

    /// Has whoever draws now draw again as answers land.
    func observeAnswers() { _ = landings }

    private func answersMoved(_ change: FormulaAnswersChange) {
        landings += 1
        // What was read stands while the answers that moved are none of the shape's or of what it read.
        let keeps = reading == nil && read.map { Set(change.slots.keys).isDisjoint(with: [$0.shape] + $0.groups.flatMap(\.shapes)) } == true
        if !keeps {
            reading?.task.cancel()
            reading = nil
            if read != nil { read = nil }
        }
        editor?.ruleChecks?.answersMoved(change)
    }

    // MARK: The names a formula is kept with

    private struct Finish: Hashable {}

    private func bind() {
        let written = written
        self.written = [:]
        guard let editor, let formulas = editor.formulas else { return }
        isBinding = true
        defer { isBinding = false }
        for type in wrong.union(written.keys).sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) {
            wrong.remove(type)
            let key = FormulaNamesKey([type])
            let rules = RuleBook.rules(of: type, in: editor), bound = rules.map { rule -> Rule in
                guard let formula = rule.formula else { return rule }
                var rule = rule
                let bound = formulas.bound(formula, for: key), isRight = formulas.problem(with: bound, for: key) == nil
                if !isRight { wrong.insert(type) }
                if isRight || written[type] != nil { rule.formula = bound }
                return rule
            }
            if bound != rules { editor.ruleWriter?.keep(bound, of: type, byAgent: written[type] ?? false) }
        }
    }

    // MARK: What a formula read

    /// What each of a shape's rules with a formula read there, a group for each under the rule's words; empty until it has been asked.
    public func shown(of shape: ShapeID) -> [RuleShownGroup] {
        if let read, read.shape == shape { return read.groups }
        ask(shape)
        return []
    }

    private func ask(_ shape: ShapeID) {
        guard reading?.shape != shape, let editor, let formulas = editor.formulas else { return }
        let rules = editor.ruleChecks?.currentChain(for: shape).filter { $0.rule.formula != nil } ?? []
        guard !rules.isEmpty else { return }
        reading?.task.cancel()
        reading = (shape, Task { [weak self] in
            let workings = await formulas.workings(rules.map { FormulaAsk($0.rule.formula ?? FormulaText(""), on: shape) })
            guard !Task.isCancelled, let self, let workings else { return }
            reading = nil
            read = (shape, zip(rules, workings).map { rule, came in
                var seen: Set<ShapeID> = []
                let shapes = (came.working?.reads ?? []).flatMap { $0.items.compactMap(\.shape) + $0.turnedAway.compactMap(\.item.shape) + $0.without.compactMap(\.shape) }
                return RuleShownGroup(label: editor.ruleWords(rule.rule, of: rule.type), shapes: shapes.filter { seen.insert($0).inserted })
            }.filter { !$0.shapes.isEmpty })
        })
    }
}

extension RuleFormulas: EditorService {
    /// Undo, redo and a file put in place bring formulas back as they were kept.
    public func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        // What a formula read is what shapes are and say, never where they are.
        if !changes.onlyMoves, read != nil || reading != nil {
            reading?.task.cancel()
            (read, reading) = (nil, nil)
        }
        if changes.replacedDocument { (written, wrong) = ([:], []) }
        guard !isBinding, !changes.restoredStep, !changes.replacedDocument, !changes.onlyMoves else {
            written = [:]
            return
        }
        for type in written.keys where !changes.byAgent { written[type] = false }
        guard !written.isEmpty || !wrong.isEmpty else { return }
        editor.undoHistory.finishing(Finish()) { [weak self] in self?.bind() }
    }
}

extension CanvasEditor {
    /// Rules with a formula: nil without `RuleFormulasPlugin`.
    public var ruleFormulas: RuleFormulas? { service(RuleFormulas.self) }

    /// What a type's rule is called: its sentence, or the formula it is checked by (a draft where there is none yet), as things are
    /// called now.
    public func ruleWords(_ rule: Rule, of type: ShapeID) -> String {
        rule.says.isEmpty ? "= " + ruleFormula(rule.formula == nil ? rule : rule.withoutDraft, of: type) : rule.says
    }

    /// A rule's formula as a person reads it: what was left half written, else the one it is checked by, by what things are called now.
    func ruleFormula(_ rule: Rule, of type: ShapeID) -> String {
        if let draft = rule.draft { return draft }
        guard let formula = rule.formula else { return "" }
        return formulas?.worded(formula, for: FormulaNamesKey([type])).text ?? formula.text
    }
}
