import AppKit
import Canvas
import DetailPanel
import Formulas
import FormulaWords
import Mentions
import QueryTranslation
import SwiftUI
import TextEditing
import Types

// A rule's box: its sentence and, under it in the one border, the formula that checks it, after a quiet `=`, what it reads in full ink.
// Both are written as they are in the panel's other boxes: typed over where they stand, done with Return or as the keyboard leaves. A
// rule with no formula has a small `=` in its corner, under the pointer or with the keyboard on it, that begins one; `=` typed on a line
// of its own under the sentence, or first in the box that adds a rule, does the same (`RuleTyped`).

/// What was typed in a rule's box: the sentence, and the formula under it where a line starts with `=`.
struct RuleTyped {
    var says: String
    /// Nil where no line starts so; empty for a `=` with nothing after it.
    var formula: String?

    @MainActor
    init(_ text: String) {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let at = lines.firstIndex(where: FormulaEntry.isFormula)
        says = lines[..<(at ?? lines.endIndex)].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        formula = at.map { FormulaEntry.text(lines[$0...].joined(separator: " ")) }
    }
}

/// One of a type's own rules: its box, the count of shapes it flags beside it, and under it what is wrong with its formula, or why a
/// changed sentence still has the formula it had, and a line for each of its chips.
struct RuleRow: View {
    let type: ShapeID
    let index: Int
    let rule: Rule
    let checks: RuleChecks?
    let chips: RuleChips?
    let lights: RuleLights?
    let mentions: MentionState?
    let editor: CanvasEditor?
    /// Whether a formula is being begun, where there is none.
    @State private var isBegun = false
    @State private var isOver = false
    @State private var isTyping = false
    @State private var width: CGFloat?
    @FocusState private var startHasKeyboard: Bool

    var body: some View {
        let box = RuleBox(type: type, index: index), key = RuleKey(type: type, says: rule.key)
        let formulas = editor?.ruleFormulas, hasFormula = rule.formula != nil || rule.draft != nil
        let shown = chips?.rule(in: box, stored: rule) ?? rule
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 6) {
                DetailBoxGroup {
                    RuleTextArea(box: box, stored: rule, label: RulesStyle.rule(index + 1), placeholder: rule.says.isEmpty ? RulesStyle.inWords : nil,
                                 height: hasFormula || isBegun ? RuleBoxStyle.height(of: shown.says, in: width, lines: 2) : RuleBoxStyle.height, chips: chips, mentions: mentions)
                    if let formulas, let editor, hasFormula || isBegun {
                        RuleFormulaArea(type: type, rule: rule, label: RulesStyle.formulaOf(index + 1), isBegun: isBegun, width: width, formulas: formulas, editor: editor,
                                        isTyping: $isTyping) { isBegun = false }
                    }
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
                .overlay(alignment: .topTrailing) {
                    if formulas != nil, !hasFormula, !isBegun { start }
                }
                FlagCount(key: key, ids: checks?.flagged(by: key) ?? [], lights: lights)
            }
            if !isTyping, let problem = formulas?.problem(of: rule, in: type) {
                DetailStatusLine(DetailStatus(problem.line, tone: .error))
            } else if !isTyping, let writer = editor?.ruleFormulaWriter, let problem = writer.problem(of: rule, in: type), let words = problem.words {
                DetailStatusLine(DetailStatus(words, tone: .warning), actions: problem.action.map { [$0.button { writer.retry(rule, of: type) }] } ?? [])
            }
            RuleChipLines(rule: shown, type: type, chips: chips, lights: lights, editor: editor)
        }
        .onHover { isOver = $0 }
    }

    /// Begins a formula: the keyboard goes to the line it is typed on.
    private var start: some View {
        Button { isBegun = true } label: {
            Text("=")
                .foregroundStyle(isOver || startHasKeyboard ? Color.secondary : .clear)
                .frame(width: RuleBoxStyle.startWidth, height: RuleBoxStyle.startWidth)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .focused($startHasKeyboard)
        .onKeyPress(.return) {
            isBegun = true
            return .handled
        }
        .accessibilityLabel(RulesStyle.checkWithFormula(index + 1))
    }
}

/// The formula a rule is checked by, typed where it stands. Return is done with it, or takes an emptied one away; left, what is typed
/// stands, and an emptied one is as it was. While the pointer is over it or the keyboard is in it, what it reads of the type's shapes is
/// lit on the board, as a field's formula lights there.
struct RuleFormulaArea: View {
    let type: ShapeID
    let rule: Rule
    let label: String
    let isBegun: Bool
    let width: CGFloat?
    let formulas: RuleFormulas
    let editor: CanvasEditor
    @Binding var isTyping: Bool
    /// What was begun is a formula now, or was left.
    let ended: () -> Void
    @State private var text = ""
    @State private var session = RuleFormulaSession()

    var body: some View {
        let kept = editor.ruleFormula(rule, of: type), session = session
        let _ = { (session.left, session.entered) = ({ finish(isDone: false) }, { light(true) }) }()
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("=").foregroundStyle(.secondary).padding(.leading, RuleBoxStyle.textInset).accessibilityHidden(true)
            DetailTextBox<RuleFormulaTextView>(Binding(get: { text }, set: { typed($0) }),
                                               height: RuleBoxStyle.height(of: text, in: width.map { $0 - RuleBoxStyle.signWidth }, lines: 4), takesKeyboard: isBegun,
                                               label: label, onCommit: { finish(isDone: true) }, make: { session.make(text: kept) })
                .padding(.leading, -RuleBoxStyle.signOverlap)
        }
        .onChange(of: kept, initial: true) { _, new in if session.key == nil { text = new } }
        .onChange(of: formulas.problem(of: rule, in: type), initial: true) { _, new in session.problem = new }
        // The keyboard in it has it lit whatever the pointer does.
        .onHover { if $0 || !session.hasKeyboard { light($0) } }
        .onDisappear {
            finish(isDone: false)
            light(false)
        }
    }

    private func typed(_ new: String) {
        if session.key == nil { session.key = rule.key }
        isTyping = true
        text = new
    }

    private func finish(isDone: Bool) {
        if !isDone { light(false) }
        defer { if isBegun { ended() } }
        guard let key = session.key else { return }
        session.key = nil
        isTyping = false
        formulas.write(text, of: key, in: type, isDone: isDone)
        // What was kept may be what was there: the box says it again.
        if FormulaEntry.text(text).isEmpty { text = editor.ruleFormula(rule, of: type) }
    }

    private func light(_ isOn: Bool) {
        guard let light = editor.formulaLight else { return }
        let cell = FormulaCell(type, RuleFormulas.slot(of: rule), .formula)
        if isOn, rule.formula != nil { light.focused = cell } else if !isOn, light.focused == cell { light.focused = nil }
    }
}

/// What the box of a formula keeps where its view, made once, reaches the latest of it.
@MainActor
final class RuleFormulaSession {
    private weak var view: RuleFormulaTextView?
    var left: () -> Void = {}
    var entered: () -> Void = {}
    /// What the rule typed in went by as typing began; nil while nothing is typed.
    var key: String?
    var problem: FormulaProblem? {
        didSet { view?.problem = problem }
    }

    var hasKeyboard: Bool { view.map { $0.window?.firstResponder === $0 } ?? false }

    func make(text: String) -> RuleFormulaTextView {
        let view = RuleFormulaTextView.make()
        view.show(text)
        view.problem = problem
        view.onLeave = { [weak self] in self?.left() }
        view.onEnter = { [weak self] _ in self?.entered() }
        self.view = view
        return view
    }
}

/// A formula typed as keyed, each of its pieces in its ink: what it reads stands out, the rest is quiet, and what is wrong is underlined.
@MainActor
final class RuleFormulaTextView: EditingTextView, DetailTextContent {
    var problem: FormulaProblem? {
        didSet { if problem != oldValue { inkPieces() } }
    }

    static func make() -> RuleFormulaTextView {
        let view = RuleFormulaTextView(usingTextLayoutManager: false)
        view.font = DetailStyle.textFont
        view.isRichText = false
        view.importsGraphics = false
        view.usesRuler = false
        view.usesFontPanel = false
        view.commitsOnLeaving = false
        view.typeAsKeyed()
        return view
    }

    var value: String { string }

    func show(_ value: String) {
        string = value
        setSelectedRange(NSRange(location: (value as NSString).length, length: 0))
        inkPieces()
    }

    override func didChangeText() {
        super.didChangeText()
        inkPieces()
    }

    private func inkPieces() {
        guard let layout = layoutManager else { return }
        let text = string, all = NSRange(location: 0, length: (text as NSString).length)
        for name in [NSAttributedString.Key.foregroundColor, .underlineStyle, .underlineColor] { layout.removeTemporaryAttribute(name, forCharacterRange: all) }
        for piece in FormulaPiece.of(text, problem: problem) {
            let from = text.index(text.startIndex, offsetBy: piece.range.lowerBound), to = text.index(text.startIndex, offsetBy: piece.range.upperBound)
            var look: [NSAttributedString.Key: Any] = [:]
            if case .reference = piece.part {} else { look[.foregroundColor] = NSColor.secondaryLabelColor }
            if piece.isWrong {
                look[.underlineStyle] = NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue
                look[.underlineColor] = NSColor.systemRed
            }
            layout.addTemporaryAttributes(look, forCharacterRange: NSRange(from..<to, in: text))
        }
    }
}

/// A rule where it is read and not written: its sentence, and the formula that checks it under it.
struct RuleWords: View {
    let rule: Rule
    let type: ShapeID
    let editor: CanvasEditor?

    var body: some View {
        if !rule.says.isEmpty { Text(rule.says).fixedSize(horizontal: false, vertical: true) }
        if rule.formula != nil, let editor { FormulaCaption(editor.ruleFormula(rule.withoutDraft, of: type)) }
    }
}

extension RuleFormulas {
    /// Writes what is typed as the formula of the rule of `type` that goes by `key`: one that reads is kept, bound as it is kept; one that
    /// doesn't is kept as a draft beside the last that did. Emptied, the formula goes once Return was pressed (`isDone`), and the rule
    /// with it where it has no words. One step, "Change Rules".
    @discardableResult
    func write(_ typed: String, of key: String, in type: ShapeID, isDone: Bool) -> Bool {
        guard let editor else { return false }
        var rules = RuleBook.rules(of: type, in: editor)
        guard let at = rules.firstIndex(where: { $0.key == key }) else { return false }
        let text = FormulaEntry.text(typed)
        if text.isEmpty {
            guard isDone else { return false }
            if rules[at].formula != nil { editor.ruleFormulaWriter?.decline(RuleKey(type: type, says: rules[at].says)) }
            (rules[at].formula, rules[at].draft) = (nil, nil)
        } else {
            rules[at] = rule(rules[at], checkedBy: text, in: type)
        }
        return editor.ruleWriter?.setRules(rules, of: type) ?? false
    }

    /// The rule with what was typed as its formula, over the one it had.
    func rule(_ rule: Rule, checkedBy text: String, in type: ShapeID) -> Rule {
        guard let formulas = editor?.formulas else { return rule }
        let kept = FormulaEntry.kept(text, over: KeptFormula(rule.formula, draft: rule.draft), for: FormulaNamesKey([type]), in: formulas)
        var rule = rule
        (rule.formula, rule.draft) = (kept.formula, kept.draft)
        return rule
    }

    /// What is wrong with a rule's formula, to say under it: what keeps it from reading, that it is no yes or no, else what working it out
    /// on the type's shapes found.
    public func problem(of rule: Rule, in type: ShapeID) -> FormulaProblem? {
        guard let formulas = editor?.formulas else { return nil }
        observeAnswers()
        let key = FormulaNamesKey([type])
        if let draft = rule.draft { return formulas.problem(with: FormulaText(draft), for: key) }
        guard let formula = rule.formula else { return nil }
        return formulas.problem(with: formula, for: key) ?? formulas.slip(ofGiver: type, Self.slot(of: rule))
    }
}

extension Rule {
    var withoutDraft: Rule {
        var rule = self
        rule.draft = nil
        return rule
    }
}
