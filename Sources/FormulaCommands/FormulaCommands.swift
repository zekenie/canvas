import Automation
import Canvas
import CanvasRPC
import Formulas
import Foundation
import Queries
import QueryLanguage
import Topology

// FormulaCommands: the command line's side of formulas. `canvas calculate` works a formula out for every shape a query finds, or for
// none, and says what it came to, each answer with what it was read from if asked. Nothing is drawn, kept or asked of a model: it is
// the answers a person would see on the board, over the same engine and the same shapes a query finds, for an agent's question
// where a formula on the board is what a person keeps.
//
// On Automation (its commands), Queries (which shapes), Formulas (what each came to) and the wire, whose JSON the answer is. It
// declares no point, and knows no shipped kind, type or property.

extension PluginID {
    public static let formulaCommands: PluginID = "formula-commands"
}

/// `canvas calculate`. Every plugin list with it needs `AutomationPlugin`, and `FormulasPlugin` (without it, `no_formulas`) with the
/// plugins that give shapes names; a query before the formula needs `QueriesPlugin`.
public struct FormulaCommandsPlugin: ListedPlugin {
    public init() {}

    public var id: PluginID { .formulaCommands }

    public func register(into registrar: inout PluginRegistrar) {
        let canvas = RPC.commandName
        registrar.automationCommand(
            "calculate", "Work a formula out for every shape a query finds, or for none, and say what it came to.",
            discussion: """
                The query (the canvas skill's reference/query.md) says which shapes; the formula (reference/formulas.md) is worked out \
                for each as it would be on the board, from what the shapes read, and each answer is listed with the shape's id and \
                title, in file order. A formula that reads no shape of its own (`avg({:is-a("Order")}.total)`) takes no query and has \
                one answer. Nothing is drawn or kept and no model is asked. --why says what each answer was read from and what was \
                left out (the first \(Calculation.most) of each, with how many there were), and, where the formula is the name of a value, \
                the formula that fills it and whose it is. A formula that can't be read is refused before anything is worked out; one a \
                shape can't do has a problem in its row. A query and a formula hold characters shells mangle: either may be given as - \
                and read from standard input, as a query is.
                """,
            params: CalculateParams.self, positionals: ["query", "formula"],
            examples: [
                CommandExample(#"\#(canvas) calculate ':is-a("<type>")' 'sum(orders[not paid].total)'"#, "A total for each shape of a type."),
                CommandExample(#"\#(canvas) calculate '"<title>"' '<value>' --why"#, "Why a shape has the value it shows: the formula that fills it, and what it read."),
                CommandExample(#"\#(canvas) calculate 'avg({:is-a("<type>")}.<value>)'"#, "One answer, from no shape."),
            ],
            describedBy: { registry in
                "The functions, as this app has them, each with what it gives. " + FormulaFunctionTable(registry: registry).functions.map { function in
                    // `sort takes a list and what to sort it by: …`; one that takes values and no more is its name.
                    "\(function.takes.map { $0.hasSuffix(".") ? String($0.dropLast()) : $0 } ?? function.name): \(function.gives)."
                }.joined(separator: " ")
            },
            runAsync: { (params: CalculateParams, context: AutomationContext) async throws(AutomationError) -> JSON in
                try await calculate(params, in: context)
            })
    }
}

/// Runs `canvas calculate`: the shapes the query finds (at most `limit`, in file order), the formula worked out for each, in
/// the engine's own runs, once the answers of the file have come or two seconds have passed.
@MainActor
func calculate(_ params: CalculateParams, in context: AutomationContext) async throws(AutomationError) -> JSON {
    let text = try params.asked()
    let editor = try context.board()
    guard let index = editor.formulas else { throw .noFormulas }
    let tree: FormulaTree
    do throws(FormulaProblem) {
        tree = try FormulaTree(reading: text)
    } catch {
        throw AutomationError(refusing: error, formula: text)
    }
    // As a query that goes by what formulas came to waits: for answers still arriving, once they've come or a while has passed.
    let settled = await editor.topology?.settled(timeout: QueryBudget.settleWait) ?? true
    var shapes: [Calculation.Subject] = []
    var found = 0, ran = "", warnings: [JSON] = []
    if let query = params.query {
        guard let queries = editor.queries else { throw .noQueries }
        do throws(QueryError) {
            let result = try await queries.run(QueryRequest(query, limit: params.limit, properties: .none, deadline: QueryBudget.commandDeadline))
            shapes = result.rows.map { Calculation.Subject(id: $0.id, title: $0.title) }
            found = result.count
            ran = result.query
            warnings = result.unanswered.map { .object(["reason": .string($0.reason.rawValue), "message": .string($0.message)]) }
        } catch {
            throw AutomationError(error, in: query)
        }
    }
    let calculation = Calculation(of: FormulaText(text, order: .labelsFirst), read: tree, isWhy: params.why, in: editor, by: index)
    let subjects: [Calculation.Subject?] = params.query == nil ? [nil] : shapes
    guard let rows = await calculation.rows(for: subjects), !Task.isCancelled else { throw .cancelled }
    // What no shape can read is the formula's, said as a refusal: the same slip for every shape.
    let there = rows.compactMap { $0 }
    if let slip = there.first?.slip, there.allSatisfy({ $0.slip?.message == slip.message }) {
        let first = subjects[rows.firstIndex { $0 != nil } ?? 0]
        throw AutomationError(refusing: await calculation.placed(slip, on: first), formula: text)
    }
    var answer: [String: JSON] = ["formula": .string(text)]
    if params.query == nil {
        answer.merge(there.first?.members ?? [:]) { _, row in row }
    } else {
        answer["query"] = .string(ran)
        // A shape deleted since the query found it has no row, and isn't counted.
        answer["count"] = .number(Double(found - (rows.count - there.count)))
        answer["rows"] = .array(there.map { .object($0.members) })
        if found > shapes.count {
            warnings.append(.object(["reason": "limited", "message": .string("Worked out for \(shapes.count) of the \(found) shapes the query found: --limit works it out for more.")]))
        }
        if !warnings.isEmpty { answer["warnings"] = .array(warnings) }
    }
    if !settled { answer["pending"] = .bool(true) }
    return .object(answer)
}

extension AutomationError {
    /// No formulas in this app.
    static var noFormulas: AutomationError { AutomationError("This app has no formulas.", reason: "no_formulas") }

    /// The run was taken back.
    static var cancelled: AutomationError { AutomationError("Cancelled.", reason: "cancelled") }

    /// A formula's own slip, as the command line refuses it: what is wrong, what was probably meant, and where in the formula.
    init(refusing slip: FormulaProblem, formula: String) {
        self.init(slip.message, reason: "bad_formula", hint: slip.offer, column: slip.range.map { $0.lowerBound + 1 }, length: slip.range.map { max($0.count, 1) },
                  statement: formula)
    }
}
