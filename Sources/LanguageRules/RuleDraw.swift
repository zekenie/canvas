import Canvas
import CanvasRPC
import Draw
import Formulas
import Foundation
import Mentions
import Types

/// `rules: {"At least 25 years old.": "year(today) - year >= 25"}` in `canvas draw`: a type's rules, each by its sentence with the formula
/// that checks it, true to leave it to the model, null to take it away; and in the type's row, what each with a formula came to.
@MainActor
enum RuleDraw {
    static let attribute = "rules"
    static let schema: JSONObject = ["type": "object", "additionalProperties": ["type": ["string", "boolean", "null"]],
                                     "description": "What must be true of each shape of a type, a sentence each, and what checks it: a formula, true for a model to judge it, null to take the rule away. The type's other rules stay."]
    private static let invalidValue = "invalid_value"
    private static let example = "\(attribute): {\"At least 25 years old.\": \"year(today) - year >= 25\"}"

    // MARK: Writing

    private enum Check {
        case formula(String)
        case judged
        case gone
    }

    /// The type's schema with each rule written in it, a new one last, in the order the script says them. What a name in a formula means
    /// is kept with it, and goes on being what it was where the formula was there.
    static func written(_ value: JSONValue, _ context: DrawAttributeContext) throws(DrawError) -> DrawAttributeWritten {
        let given = try given(value, as: context.text)
        guard let held = context.held(TypeSchemaProperty.key)?.stringValue else {
            throw DrawError("only a type has rules, for every shape of it", reason: invalidValue, hint: "write it on the type, or give this shape a schema")
        }
        var rules = RuleBook.rules(inSchema: held), warnings: [DrawIssue] = []
        let before = context.before(TypeSchemaProperty.key)?.stringValue.map(RuleBook.rules(inSchema:)) ?? []
        let index = context.editor.formulas
        let names = context.editor.types?.isType(context.shape) == true ? FormulaNamesKey([context.shape]) : nil
        for (says, check) in given {
            let at = rules.firstIndex { called(says, $0) }, alone = at.map { rules[$0].says.isEmpty } ?? false
            switch check {
            case .gone:
                if let at { rules.remove(at: at) } else if !before.contains(where: { called(says, $0) }) {
                    warnings.append(DrawIssue("\(quoted(says)): it has no rule that says that, so none was taken away", field: attribute, hint: nil))
                }
            case .judged:
                guard !alone else {
                    throw DrawError("\(quoted(says)) is a rule of a formula alone: it has no words for a model to judge", reason: invalidValue,
                                    hint: "null takes it away; a sentence and true is a rule a model judges")
                }
                if let at { (rules[at].formula, rules[at].draft) = (nil, nil) } else { rules.append(Rule(says: says)) }
            case .formula(let text):
                // A formula alone given another goes by that one from then on: said again, the script finds it changed already.
                if at == nil, isWrittenFormula(says), rules.contains(where: { $0.says.isEmpty && $0.key == text }) { continue }
                let old = (at.map { rules[$0] } ?? before.first { called(says, $0) })?.formula?.names ?? [:]
                var formula = FormulaText(text, names: old)
                if let index, let names {
                    formula = index.bound(FormulaText(text, names: FormulaDraw.meant(by: text, before: old, index, for: names)), for: names)
                    if let problem = index.problem(with: formula, for: names) {
                        warnings.append(DrawIssue("\(quoted(says)): \(problem.message)", field: attribute, hint: problem.offer))
                    }
                }
                if let at { (rules[at].formula, rules[at].draft) = (formula, nil) } else {
                    // Its formula in the place of its words is a rule of a formula alone.
                    rules.append(Rule(says: FormulaEntry.text(says) == text ? "" : says, formula: formula))
                }
            }
        }
        guard rules != RuleBook.rules(inSchema: held) else { return DrawAttributeWritten([:], warnings: warnings) }
        guard let text = HeldDirective(name: RuleBook.directive).text(held, setting: rules.isEmpty ? nil : RuleBook.literal(rules)) else {
            throw DrawError("its schema isn't a JSON object with fields, so it can't hold rules", reason: invalidValue)
        }
        return DrawAttributeWritten([TypeSchemaProperty.key: .string(text)], warnings: warnings)
    }

    /// Whether a script's words name a rule: its sentence, or, of one with none, its formula, with or without the `=` it is shown with.
    private static func called(_ says: String, _ rule: Rule) -> Bool {
        rule.key == says || rule.says.isEmpty && FormulaEntry.text(says) == rule.key
    }

    /// Whether a rule's words are a formula's: they read as one, and are more than one word, which a sentence may be.
    private static func isWrittenFormula(_ says: String) -> Bool {
        let text = FormulaEntry.text(says)
        return text.contains { !$0.isLetter } && FormulaDraw.unreadable(text, named: says) == nil
    }

    /// The rules a statement gives, in the order it says them; every one that can't be is a refusal of its own.
    private static func given(_ value: JSONValue, as text: String) throws(DrawError) -> [(says: String, check: Check)] {
        guard let given = value.objectValue else {
            throw DrawError("\(attribute): takes a sentence for each rule, and what checks it", reason: invalidValue, hint: example)
        }
        let names = (try? JSONReader.read(text))?.members?.map(\.key) ?? given.keys.sorted()
        var checks: [(says: String, check: Check)] = [], refusals: [DrawError] = []
        for name in names {
            let says = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !says.isEmpty else {
                refusals.append(DrawError("a rule needs its sentence: what must be true of each shape", reason: invalidValue, hint: example))
                continue
            }
            switch given[name] ?? .null {
            case .null: checks.append((says, .gone))
            case .bool(true): checks.append((says, .judged))
            case .string(let formula):
                if let refusal = FormulaDraw.unreadable(formula, named: quoted(says)) { refusals.append(refusal) } else { checks.append((says, .formula(formula))) }
            case let other:
                refusals.append(DrawError("\(quoted(says)): \(other.compactText) checks nothing", reason: invalidValue, hint: "a formula, true for a model to judge it, or null to take it away"))
            }
        }
        guard refusals.isEmpty else { throw DrawError.several(refusals) }
        return checks
    }

    private static func quoted(_ says: String) -> String { "“\(says)”" }

    // MARK: What they came to

    /// How many of the shapes a rule flags its type's row names.
    private static let named = 5

    static func applies(to drawn: [AnyShapeRecord], in editor: CanvasEditor) -> Bool {
        editor.formulas != nil && drawn.contains { $0[TypeSchemaProperty.self].map { RuleBook.rules(inSchema: $0.text).contains { $0.formula != nil } } ?? false }
    }

    /// For each type, by rule: how many shapes it was worked out for, how many of those it flags, how many it has no answer for, and the
    /// first it flags, by what each is called. Those whose answers are still on their way are counted apart.
    static func reports(of shapes: [ShapeID], in editor: CanvasEditor) -> [ShapeID: DrawShapeReport] {
        guard let formulas = editor.formulas, let checks = editor.ruleChecks else { return [:] }
        var reports: [ShapeID: DrawShapeReport] = [:]
        for type in shapes {
            let rules = RuleBook.rules(of: type, in: editor).filter { $0.formula != nil }
            guard !rules.isEmpty else { continue }
            let instances = (editor.types?.allInstances(of: type) ?? []).compactMap { editor.shape(inFile: $0) }.filter { checks.isOfCheckedKind($0) }
            var said: JSONObject = [:], slips: [DrawIssue] = []
            for rule in rules {
                let chained = ChainedRule(rule: rule, type: type, typeName: "")
                var count = 0, blank = 0, pending = 0, flagged: [AnyShapeRecord] = []
                for shape in instances {
                    if formulas.isBusy, formulas.sources(of: shape.id)[RuleFormulas.slot(of: rule)] == nil {
                        pending += 1
                        continue
                    }
                    count += 1
                    switch checks.state(of: chained, on: shape.id) {
                    case .flags: flagged.append(shape)
                    case .unanswered: blank += 1
                    default: break
                    }
                }
                let first = flagged.map { (called: FormulaDraw.called($0, in: editor), id: $0.id.description) }
                    .sorted { ($0.called.order, $0.id) < ($1.called.order, $1.id) }.prefix(named)
                var members: JSONObject = ["shapes": .number(Double(count)), "flags": .number(Double(flagged.count)), "blank": .number(Double(blank)),
                                           "first": .array(first.map { .object($0.called.members) })]
                if pending > 0 { members["pending"] = .number(Double(pending)) }
                said[rule.key] = .object(members)
                // Said as the rule was written, where its names alone show it.
                if let slip = formulas.problem(ofGiver: type, RuleFormulas.slot(of: rule)), let formula = rule.formula,
                   formulas.problem(with: formula, for: FormulaNamesKey([type])) == nil {
                    slips.append(DrawIssue("\(quoted(rule.key)): \(slip.message)", field: attribute, hint: slip.offer))
                }
            }
            reports[type] = DrawShapeReport(warnings: slips, members: [attribute: .object(said)])
        }
        return reports
    }
}
