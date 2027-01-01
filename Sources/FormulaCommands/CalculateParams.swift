import Automation
import Canvas
import CanvasRPC
import Foundation
import Queries

/// What `canvas calculate` takes: which shapes (a query, none for a formula that reads no shape), the formula, whether to say what
/// each answer was read from, and how many shapes to work it out for at most.
struct CalculateParams: SchemaDefined {
    static let properties = Properties<CalculateParams>(title: "calculate") {
        Property("query", \.query).keywords(["x-stdin": true, "x-value-name": "query"])
            .description("Which shapes to work the formula out for, in the query language (`\(RPC.commandName) query --ask` writes one). Without one, it is worked out once, for no shape.")
        Property("formula", \.formula).required().keywords(["x-stdin": true, "x-value-name": "formula", "x-timeout": .number(CalculateParams.wait)])
            .description("What to work out, as the canvas skill's reference/formulas.md writes one.")
        Property("why", \.why).description("Say what each answer was read from and what was left out, and for a value's name, the formula that fills it and whose it is.")
        Property("limit", \.limit).minimum(1).maximum(Double(CalculateParams.most))
            .description("The most shapes to work it out for, the first the query finds.")
    }

    /// The most shapes one run works a formula out for.
    static let most = 1_000
    /// How long `canvas` waits for the answers, in seconds: longer than for a query alone, which has taken its time before a formula
    /// that may read the whole file is worked out for each shape it found.
    static let wait: Double = 60

    var query: String?
    var formula = ""
    var why = false
    var limit = QueryBudget.rows

    /// The formula, which must say something.
    func asked() throws(AutomationError) -> String {
        let formula = formula.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !formula.isEmpty else {
            throw AutomationError("Say what to work out: a formula, as sum(incoming.cost).", reason: "invalid_params",
                                  hint: "`\(RPC.commandName) help calculate` says what it takes.", invalidParams: true)
        }
        return formula
    }
}
