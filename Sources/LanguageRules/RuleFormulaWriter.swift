import Canvas
import Formulas
import FormulaWords
import Foundation
import Observation
import Types

// A sentence that needs no judging, checked by a formula: as a rule's sentence is written in the panel, the editor's language model is asked,
// in a call of its own (FormulaWords, with words for rules after its own: `Shipped/ask-rule-calc.txt`), for the formula that checks it, or
// to say that it has to be judged. The formula lands in the step that wrote the sentence, under it, so one ⌘Z takes both back. Until it
// does, and where none comes, the rule is the decision model's.

/// One editor's asker of formulas for sentences. Nothing waits for it. Of a question that fails nothing is said where the sentence has no
/// formula: the rule is judged as any other. One that goes on being checked by the formula its sentence had before says so (`problem(of:)`).
@MainActor
@Observable
public final class RuleFormulaWriter {
    @ObservationIgnored private weak var editor: CanvasEditor?
    /// What the model is told of a rule; nil in an executable that isn't the product, which asks nothing.
    private let prompt: String?
    /// The questions out, by the rule each is for.
    @ObservationIgnored private var asking: [RuleKey: Task<Void, Never>] = [:]
    /// The rules the model's formula was written on, and whether each has one as the board is now; and those it was taken off by hand,
    /// which aren't asked about again.
    @ObservationIgnored private var landed: [RuleKey: Bool] = [:]
    @ObservationIgnored private var declined: Set<RuleKey> = []
    /// The rules whose sentence changed and whose formula, the one the sentence had before, nothing answered for: that formula, and why.
    private var unanswered: [RuleKey: (formula: String, why: FormulaWordsProblem)] = [:]

    init(prompt: String?, editor: CanvasEditor) {
        self.prompt = prompt
        self.editor = editor
    }

    /// Whether a question is out.
    public var isAsking: Bool { !asking.isEmpty }

    /// The step a sentence is written in, which its formula lands in.
    private struct Step: Hashable {
        let rule: RuleKey
    }

    /// Whether the model is asked about a sentence of `type` with no formula typed for it: one with no phrase that finds shapes, which are
    /// there to be judged by; and not one its formula was taken off.
    private func asks(_ rule: Rule, of type: ShapeID) -> Bool {
        guard prompt != nil, editor?.formulaWords?.isAvailable == true, !rule.says.isEmpty, rule.find.isEmpty, rule.draft == nil else { return false }
        return rule.formula != nil || !declined.contains(RuleKey(type: type, says: rule.says))
    }

    /// Writes `rules` as `type`'s, where the sentence of the one at `index` was just typed, and asks for its formula. One that had a formula
    /// keeps it until the answer: the same, another, or none where it has to be judged now.
    func write(_ rules: [Rule], of type: ShapeID, asking index: Int) {
        guard let writer = editor?.ruleWriter else { return }
        let rule = rules[index], key = RuleKey(type: type, says: rule.says)
        guard asks(rule, of: type) else {
            writer.setRules(rules, of: type)
            return
        }
        guard writer.setRules(rules, of: type, coalescing: Step(rule: key)) else { return }
        ask(rule, key)
    }

    /// Why a rule is still checked by the formula its sentence had before it changed: nil once it has another, or was asked about again.
    public func problem(of rule: Rule, in type: ShapeID) -> FormulaWordsProblem? {
        guard let held = unanswered[RuleKey(type: type, says: rule.says)], held.formula == rule.formula?.text, rule.draft == nil else { return nil }
        return held.why
    }

    /// Asks again about a rule whose question failed.
    func retry(_ rule: Rule, of type: ShapeID) {
        guard problem(of: rule, in: type) != nil else { return }
        ask(rule, RuleKey(type: type, says: rule.says))
    }

    private func ask(_ rule: Rule, _ key: RuleKey) {
        if unanswered[key] != nil { unanswered[key] = nil }
        guard let editor, let prompt, let words = editor.formulaWords else { return }
        let names = FormulaNamesKey([key.type])
        let test = FormulaWordsTest(prompt: prompt, fills: "whether a rule of the type \(editor.types?.name(of: key.type) ?? RulesStyle.untitled) holds (yes or no)",
                                    had: editor.ruleFormula(rule, of: key.type), accepts: .yesNo)
        let sample = editor.ruleChips?.samples(of: key.type).first
        asking[key]?.cancel()
        asking[key] = Task { [weak self] in
            let answer: Result<String, FormulaWordsProblem>
            do throws(FormulaWordsProblem) {
                answer = .success(try await words.ask(rule.says, for: names, as: test, on: sample))
            } catch {
                answer = .failure(error)
            }
            guard !Task.isCancelled else { return }
            self?.land(answer, on: rule, key)
        }
    }

    /// Writes what came, if the rule is as it was when it was asked about: a formula typed meanwhile, a sentence changed or taken away lets
    /// the answer go.
    private func land(_ answer: Result<String, FormulaWordsProblem>, on asked: Rule, _ key: RuleKey) {
        asking[key] = nil
        guard let editor, let formulas = editor.ruleFormulas else { return }
        let held = RuleBook.rules(of: key.type, in: editor)
        var rules = held
        guard let at = rules.firstIndex(where: { $0.says == asked.says }), rules[at].draft == nil, rules[at].find.isEmpty,
              rules[at].formula?.text == asked.formula?.text, !editor.isReadOnly(inFile: key.type) else { return }
        switch answer {
        case .success(let text):
            let checked = formulas.rule(rules[at], checkedBy: text, in: key.type)
            guard checked.draft == nil else { return }
            rules[at] = checked
        case .failure(.cannot): rules[at].formula = nil
        case .failure(let why):
            if let formula = rules[at].formula { unanswered[key] = (formula.text, why) }
            return
        }
        guard rules != held else { return }
        editor.undoHistory.resume(Step(rule: key))
        guard editor.byItself({ editor.ruleWriter?.setRules(rules, of: key.type, coalescing: Step(rule: key)) }) == true, rules[at].formula != nil else { return }
        landed[key] = true
        declined.remove(key)
    }

    /// The formula was taken off a rule by hand: its sentence is to be judged.
    func decline(_ key: RuleKey) {
        guard !key.says.isEmpty else { return }
        declined.insert(key)
        asking.removeValue(forKey: key)?.cancel()
    }
}

extension RuleFormulaWriter: EditorService {
    public func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        if changes.replacedDocument {
            for task in asking.values { task.cancel() }
            (asking, landed, declined, unanswered) = ([:], [:], [], [:])
            return
        }
        // An undo that takes back a formula the model wrote says no to it, and a redo yes. One that went as the rule was written says neither.
        guard !landed.isEmpty, !changes.onlyMoves else { return }
        let touched = changes.shapeIDs.union(changes.elsewhere)
        for (key, had) in landed where touched.contains(key.type) {
            let has = RuleBook.rules(of: key.type, in: editor).contains { $0.says == key.says && $0.formula != nil }
            guard has != had else { continue }
            landed[key] = has
            guard changes.restoredStep else { continue }
            if has { declined.remove(key) } else { declined.insert(key) }
        }
    }
}

extension CanvasEditor {
    /// What asks for a sentence's formula: nil without `RuleFormulasPlugin`.
    public var ruleFormulaWriter: RuleFormulaWriter? { service(RuleFormulaWriter.self) }
}
