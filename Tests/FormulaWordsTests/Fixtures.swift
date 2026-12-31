import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import FormulaWords
import Formulas
import Foundation
import LanguageModels
import Queries
import QueryTranslation
import TestKit
import Topology

// What a question to the model is told of: customers and their orders, as a plugin of this module's tests gives a file's names
// (a customer has a name, a region and an average order, and a row of orders; an order a total, a day and whether it is paid), and
// chores of those types with values typed on them.

enum Label {}
extension Label: ShapeProperty {
    static let key: PropertyKey = "label"
    static var defaultValue: String? { nil }
    static func isNone(_ value: String) -> Bool { value.allSatisfy(\.isWhitespace) }
}

/// The values typed on a shape, by name.
struct TypedValues: Codable, Hashable, Sendable {
    var values: [String: JSONValue] = [:]
}

extension TypedValues: SchemaDescribed {
    static func schema(in _: inout SchemaDefinitions) -> JSONObject { ["type": "object"] }
}

enum Typed {}
extension Typed: ShapeProperty {
    static let key: PropertyKey = "typed"
    static var defaultValue: TypedValues? { nil }
    static func isNone(_ value: TypedValues) -> Bool { value.values.isEmpty }
}

/// The types a shape is of.
enum Sorts {}
extension Sorts: ShapeProperty {
    static let key: PropertyKey = "sorts"
    static var defaultValue: [ShapeID]? { nil }
    static func isNone(_ value: [ShapeID]) -> Bool { value.isEmpty }
}

let customerType = ShapeID(UUID(uuidString: "00000000-0000-4000-8000-0000000000C1")!)
let orderType = ShapeID(UUID(uuidString: "00000000-0000-4000-8000-0000000000C2")!)
let hardType = ShapeID(UUID(uuidString: "00000000-0000-4000-8000-0000000000C3")!)
let acme = ShapeID(UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!)
/// A shape of no type, with values of its own.
let loose = ShapeID(UUID(uuidString: "00000000-0000-4000-8000-0000000000A2")!)

/// The names of customers and orders, and what is typed on a shape. The customer has `extra` fields besides its three.
func namesPlugin(extra: Int, formulas: Bool = true) -> Contributor {
    Contributor(id: "customers") { registrar in
        registrar.declare(Label.self)
        registrar.declare(Typed.self)
        registrar.declare(Sorts.self)
        registrar.optIn(Chore.self, to: Label.self)
        registrar.optIn(Chore.self, to: Typed.self)
        registrar.optIn(Chore.self, to: Sorts.self)
        if formulas { registrar.optIn(Chore.self, to: FormulasProperty.self) }
        registrar.queryNames(attribute: Label.key.rawValue,
                             source: { kind, registry in registry.properties(for: kind).contains(Label.key) ? .named : .none },
                             named: { $0[Label.self] }, derived: { _, _ in nil }, fold: { $0 })
        if formulas {
            registrar.formulaNames(
                givers: { _ in [customerType, orderType, hardType] },
                key: { FormulaNamesKey($0[Sorts.self] ?? []) },
                names: { key, _ in names(of: key, extra: extra) },
                typed: { record, key in record[Typed.self]?.values[key] },
                typedKeys: { record in record[Typed.self]?.values.keys.sorted() ?? [] })
        }
        registrar.queryAskFact(tag: FormulaWordsPlugin.typesTag) { _, _ in "Customer: name (text), region (any of East|West)\nOrder: total (number)" }
    }
}

@MainActor func names(of key: FormulaNamesKey, extra: Int) -> FormulaNames {
    switch key.givers {
    case [customerType]:
        let order = FormulaNamesKey([orderType])
        let more = (0..<extra).map { FormulaNames.Value(key: "extra\($0)", label: "extra \($0)", kind: .number, giver: customerType) }
        return FormulaNames(title: "Customer", values: [
            FormulaNames.Value(key: "name", label: "name", kind: .text, giver: customerType),
            FormulaNames.Value(key: "region", label: "region", kind: .choice([.text("East"), .text("West")]), giver: customerType),
            FormulaNames.Value(key: "averageOrder", label: "average order", kind: .number, giver: customerType, formula: FormulaText("avg(orders.total)")),
        ] + more, rows: [FormulaNames.Row(label: "orders", declared: [], searches: [], far: [order])], targets: ["$color": FormulaNames.Target()])
    case [orderType]:
        return FormulaNames(title: "Order", values: [
            FormulaNames.Value(key: "total", label: "total", kind: .number, giver: orderType),
            FormulaNames.Value(key: "placed", label: "placed", kind: .day, giver: orderType),
            FormulaNames.Value(key: "paid", label: "paid", kind: .yesNo, giver: orderType),
        ])
    case [hardType]:
        // Names no formula says as they are, a choice of forty, and rows called alike.
        let order = FormulaNamesKey([orderType])
        func value(_ key: String, _ label: String, _ kind: FormulaKind = .number) -> FormulaNames.Value { FormulaNames.Value(key: key, label: label, kind: kind, giver: hardType) }
        return FormulaNames(title: "Studio", values: [
            value("budget", "2026 budget"), value("today", "today", .day), value("duty", "tax and duty"), value("shipping", "shipping/handling"), value("visits", "visits"),
            value("size", "size", .choice((1...40).map { .text("size \($0)") })),
        ], rows: ["shows", "Shows", "visits"].map { FormulaNames.Row(label: $0, declared: [], searches: [], far: [order]) })
    default:
        return FormulaNames()
    }
}

/// An editor over Acme, a customer with values typed on it, and Van, which is of no type, asking `model` in `style`; what is left out is not in its list of plugins.
@MainActor func wordsHarness(_ model: ScriptedLanguageModel?, prompt: String? = "WRITE A FORMULA", style: AskStyle? = nil, formulas: Bool = true,
                             extra: Int = 0, asks: Bool = true, more: [any CanvasPlugin] = []) throws -> EditorHarness {
    var plugins: [any CanvasPlugin] = [ChoresPlugin(), TopologyPlugin(), QueriesPlugin()]
    if formulas { plugins.append(FormulasPlugin(today: { FormulaDay(year: 2026, month: 12, day: 13) })) }
    plugins.append(namesPlugin(extra: extra, formulas: formulas))
    if let model { plugins.append(LanguageModelsPlugin(model: model)) }
    if let style { plugins.append(QueryTranslationPlugin(prompt: "Write a query.", referenceRule: "", style: style)) }
    if asks, let prompt { plugins.append(FormulaWordsPlugin(prompt: prompt)) }
    var sample = AnyShapeRecord(ShapeRecord(id: acme, Chore(CGRect(x: 0, y: 0, width: 100, height: 60))))
    sample[Label.self] = "Acme"
    sample[Sorts.self] = [customerType]
    sample[Typed.self] = TypedValues(values: ["name": .string("Acme"), "region": .string("West"), "notes": .number(1480.5), "vip": .bool(true)])
    var other = AnyShapeRecord(ShapeRecord(id: loose, Chore(CGRect(x: 200, y: 0, width: 100, height: 60))))
    other[Label.self] = "Van"
    other[Typed.self] = TypedValues(values: ["cost": .string("soon"), "nightsAway": .number(3)])
    return try EditorHarness(plugins: plugins + more, document: CanvasDocument(shapes: [sample, other]))
}

/// What `ask` came to: the formula, or why there is none.
@MainActor func asked(_ words: String, on h: EditorHarness, filling slot: String = "averageOrder", of givers: [ShapeID] = [customerType],
                      sample: ShapeID? = acme) throws -> Result<String, FormulaWordsProblem> {
    let writer = try require(h.editor.formulaWords)
    return try awaitResult { () async -> Result<String, FormulaWordsProblem> in
        do throws(FormulaWordsProblem) { return .success(try await writer.ask(words, for: FormulaNamesKey(givers), filling: slot, on: sample)) } catch { return .failure(error) }
    }
}

/// What a question is asked: the user message of its first request.
@MainActor func message(_ model: ScriptedLanguageModel, _ place: Int = 0) -> String { model.requests[place].messages.first?.text ?? "" }
