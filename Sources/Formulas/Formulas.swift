import Canvas
import Foundation

// Formulas: what a shape's values come to when they are worked out from other shapes. A formula reads as a spreadsheet's does,
// with names and queries where a spreadsheet has cells: `avg(orders.total)` is the average of the totals of the orders that
// point at this customer. On a type (a shape others take their names from: here, a giver) it fills every shape of the type, each
// with its own answer; on a shape, only that shape.
//
// An engine on Queries, which finds every shape a formula reads (a relationship's row, what is inside a place, a query in
// braces), and on Topology, which says what those shapes are joined to and kept in. It knows no field, type, color or title: what
// names a shape answers to and what is typed under them come through a point (`FormulaNames`, filled by the plugin that keeps
// named values), and so do the properties that take a formula besides them (`FormulaTargets`) and the functions a formula may
// call (`FormulaFunctions`).
//
// Answers are kept (`FormulaIndex`, `editor.formulas`) and never saved: nothing here writes to a document or makes a step.
// `Language/` reads a formula and works it out for one shape over a `FormulaWorld`; `Answers/` keeps what every formula of the
// file came to, with what each read, so a commit works out again only what it changed; `Showing/` is what the plugins that draw
// values share: where each stands, how one is lit, and how a formula is written out.

extension PluginID {
    public static let formulas: PluginID = "formulas"
}

/// The formulas engine's plugin: the property a shape keeps its own formulas in, the service that keeps answers
/// (`editor.formulas`) and the points the plugins that own a meaning fill. It needs `QueriesPlugin` and `TopologyPlugin`:
/// without them no formula has an answer.
public struct FormulasPlugin: ListedPlugin {
    private let today: @MainActor () -> FormulaDay

    public init() { self.init(today: { FormulaDay(Date(), in: .autoupdatingCurrent) }) }

    /// With a day of its own: what `today` says in a formula.
    public init(today: @escaping @MainActor () -> FormulaDay) { self.today = today }

    public var id: PluginID { .formulas }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.declare(FormulasProperty.self)
        for function in FormulaFunctionTable.standard.functions { registrar.formulaFunction(function) }
        let today = today
        registrar.service { FormulaIndex(editor: $0, today: today) }
        registrar.service { FormulaLight(editor: $0) }
    }
}
