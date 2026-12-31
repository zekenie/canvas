import Canvas
import Formulas
import Validation

/// What is wrong with formulas, as issues on the shapes it is about: a slip in a giver's formula (said once, there, with what was meant), a
/// loop (on each shape of it), and a shape whose own values are the trouble (`Total’s cost is “soon”, not a number.`, `Region is East or
/// West.`). Nothing on a shape that only waits for another's trouble, or for its first answer. A plugin of its own, so a list without
/// Validation leaves it out.
public struct FormulaIssuesPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .formulaIssues }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.service { FormulaTrouble(editor: $0) }
        registrar.forShapes(holding: FormulasProperty.self) { shapes in
            shapes.validate(ignoringMoves: true) { shape, context in
                context.service(FormulaTrouble.self)?.issues(of: shape.id) ?? []
            }
            shapes.issuesSaid { shape, issue, editor in editor.service(FormulaTrouble.self)?.isSaid(issue, by: shape) == true }
        }
    }
}

/// The trouble formulas are in, by shape and slot, kept as answers land: what a shape's rule says, and which shapes to check again when it
/// moves. Keeps one line for each trouble and nothing of the shapes.
@MainActor
final class FormulaTrouble {
    private unowned let editor: CanvasEditor
    private let index: FormulaIndex?
    /// Where a giver's formula doesn't read, by slot.
    private var slips: [ShapeID: [String: String]] = [:]
    /// What one shape's own values did to its answers, by slot: a line for each giver that checks by it.
    private var answers: [ShapeID: [String: [String]]] = [:]

    init(editor: CanvasEditor) {
        self.editor = editor
        index = editor.formulas
        index?.onChange { [weak self] change in self?.answersDidChange(change) }
    }

    /// The issues of a shape, errors, by slot: one of a property's many slots is filed under its caption, its key being no name.
    func issues(of shape: ShapeID) -> [ValidationIssue] {
        // Asked of every shape a check reaches: most have no trouble, and cost two lookups.
        let (slipped, troubled) = (slips[shape], answers[shape])
        guard slipped != nil || troubled != nil else { return [] }
        let lines = (slipped ?? [:]).mapValues { [$0] }.merging(troubled ?? [:]) { slip, _ in slip }
        return lines.sorted { $0.key < $1.key }.flatMap { slot, lines in
            let field = field(of: slot, on: shape)
            return lines.map { ValidationIssue.error($0, field: field) }
        }
    }

    /// Whether a shape says an issue of these itself: the formula of each slot it's about does (`FormulaTarget.isTroubleSaid`).
    func isSaid(_ issue: ValidationIssue, by record: AnyShapeRecord) -> Bool {
        let slots = [slips[record.id]?.filter { $0.value == issue.message }.map(\.key), answers[record.id]?.filter { $0.value.contains(issue.message) }.map(\.key)]
            .compactMap(\.self).joined().filter { field(of: $0, on: record.id) == issue.field }
        return !slots.isEmpty && slots.allSatisfy { index?.target($0, of: record.kind)?.isTroubleSaid(of: $0, on: record, in: editor) == true }
    }

    private func field(of slot: String, on shape: ShapeID) -> String {
        guard let index, let record = editor.shape(inFile: shape), let target = index.target(slot, of: record.kind), type(of: target).hasManySlots else { return slot }
        return target.caption(of: slot)
    }

    private func answersDidChange(_ change: FormulaAnswersChange) {
        guard let index else { return }
        var moved = Set<ShapeID>()
        // The givers' formulas to look at: those told of, those that had a slip, and those of the answers that landed, since some slips
        // only show as a shape is worked out, and neither their coming nor their going is told of for the giver.
        var givers = change.slots
        for (shape, slots) in slips { givers[shape, default: []].formUnion(slots.keys) }
        for shape in change.slots.keys {
            var troubled: [String: [String]] = [:]
            for (slot, answer) in index.standing(on: shape) {
                guard let problem = answer.problem else { continue }
                if Self.isTrouble(problem, of: answer) {
                    let line = shown(problem, of: shape, slot).line
                    if troubled[slot]?.contains(line) != true { troubled[slot, default: []].append(line) }
                }
                if problem.kind == .waits, case .giver(let giver) = answer.source { givers[giver, default: []].insert(slot) }
            }
            if troubled != (answers[shape] ?? [:]) { moved.insert(shape) }
            answers[shape] = troubled.isEmpty ? nil : troubled
        }
        for (giver, slots) in givers {
            var slipped = slips[giver] ?? [:]
            for slot in slots { slipped[slot] = index.slip(ofGiver: giver, slot)?.line }
            if slipped != (slips[giver] ?? [:]) { moved.insert(giver) }
            slips[giver] = slipped.isEmpty ? nil : slipped
        }
        guard !moved.isEmpty else { return }
        editor.onceSettled { [weak editor] in editor?.validation?.recheck(moved) }
    }

    /// A slip of a shape's own formula, by the names the board shows it in; any other problem as it is.
    private func shown(_ problem: FormulaProblem, of shape: ShapeID, _ slot: String) -> FormulaProblem {
        guard let index, problem.kind == .slip, let record = editor.shape(inFile: shape), let formula = record[FormulasProperty.self]?[slot]?.formula else { return problem }
        return index.shown(problem, of: formula, for: index.key(of: record))
    }

    /// Whether a problem is the shape's own to say: a loop, words where a number goes, an answer that doesn't fit, and a shape's own
    /// formula that doesn't read. A shape that waits for another's trouble says nothing.
    private static func isTrouble(_ problem: FormulaProblem, of answer: FormulaAnswer) -> Bool {
        switch problem.kind {
        case .loop, .value, .unfit: true
        case .slip: answer.source == .own
        case .unfinished, .waits: false
        }
    }
}

extension FormulaTrouble: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        for shape in changes.removed {
            slips[shape] = nil
            answers[shape] = nil
        }
    }
}
