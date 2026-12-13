@_spi(Host) import Canvas
import CanvasTesting
import Formulas
import Foundation
import LanguageModels
import Queries
import TestKit
import Titles
import Topology
import Types
import Validation

// A type's words that ask for a value worked out come back from the model as a field with its formula, and the formula is what is
// kept: what the model is told of what a formula can read, what it writes bound before it is kept, what stays letter for letter,
// and what a change to a formula alone asks of the words.

/// Customers place orders: an Order has a total, a cost each, a day and whether it is paid, and a customer's row of them is
/// `orders`. The customer's words say its name and are in step with its schema.
@MainActor private struct Shop {
    let bench: SyncBench
    let customer: ShapeID
    let order: ShapeID
    let placedBy: ShapeID
    /// The arrow that names the customer's row `orders`.
    let orders: ShapeID

    var editor: CanvasEditor { bench.editor }
    var index: FormulaIndex { editor.formulas! }
}

private let customerSchema = #"{"type": "object", "properties": {"name": {"type": "string"}, "region": {"type": "string", "enum": ["East", "West"]}}}"#
private let customerWords = "A customer: its name and region"

@MainActor private func shop(customer schema: String = customerSchema, words: String = customerWords) throws -> Shop {
    let bench = try SyncBench(more: [RowSlipsPlugin(), BondsPlugin(), RelaysPlugin(), PocketsPlugin(), QueriesPlugin(), TitleQueriesPlugin(),
                                     ValidationQueriesPlugin(), TypeQueriesPlugin(), FormulasPlugin(), TypeFormulasPlugin()])
    let editor = bench.editor
    let order = editor.addType(#"""
    {"type": "object", "properties": {"total": {"type": "number"}, "unit_price": {"type": "number", "title": "cost each"}, "placed": {"type": "string", "format": "date"}, "paid": {"type": "boolean"}}}
    """#, words: "An order: its total, cost each, day and whether it is paid", title: "Order")
    let placedBy = editor.addRelationshipType("Placed by")
    let customer = editor.addType(schema, words: words, title: "Customer", at: CGPoint(x: 700, y: 40))
    editor.addBond(order, placedBy)
    let orders = editor.addBond(placedBy, customer, name: "orders")
    return Shop(bench: bench, customer: customer, order: order, placedBy: placedBy, orders: orders)
}

private let averageOrder = #"{"type": "object", "properties": {"name": {"type": "string"}, "region": {"type": "string", "enum": ["East", "West"]}, "averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)"}}}"#

@MainActor private func said(_ shop: Shop, _ field: String) -> KeptFormula? {
    shop.editor.fieldDefiner?.formula(ofField: field, in: shop.customer)
}

@MainActor private let formulaWordsCase1 = test("a type's words are sent what its formulas can read: its values with their kinds, its rows and the values of what each leads to; and what a formula is, as the schema says it") {
    let s = try shop()
    s.bench.typeWords(s.customer, customerWords + ", and the average total of its orders")
    s.bench.sync(s.customer, answer: averageOrder)
    let request = try require(s.bench.model.lastRequest)
    expectEqual(request.system, SchemaPrompts.system(.toSchema, formulas: true))
    expect(request.system?.contains(SchemaPrompts.toSchemaFormulas) == true)
    let message = try require(s.bench.message(0))
    expect(message.contains("""
    <reads>
    Values:
    - name (text)
    - region (choice of East, West)
    Rows:
    - orders (Order): total (number), cost each (number), placed (day), paid (yes or no)
    </reads>
    """), message)
    expect(message.range(of: "<reads>")!.lowerBound < message.range(of: "<prompt>")!.lowerBound, "before the words")
}

@MainActor private let formulaWordsCase2 = test("a type of an editor whose formulas nothing works out is told nothing of formulas, and its request is what it was") {
    let b = try SyncBench()
    let id = b.place()
    b.typeWords(id, "a pet in my household")
    b.sync(id, answer: petSchema)
    expectEqual(b.model.lastRequest?.system, SchemaPrompts.system(.toSchema))
    expect(b.message(0)?.contains("<reads>") == false)
    expect(SchemaPrompts.system(.toSchema, formulas: true).contains(SchemaPrompts.toSchemaFormulas))
    expect(!SchemaPrompts.system(.toSchema).contains(SchemaPrompts.toSchemaFormulas))
    expect(!SchemaPrompts.system(.toPrompt).contains(SchemaPrompts.toPromptFormulas))
}

@MainActor private let formulaWordsCase3 = test("a formula the model writes is kept bound: the row by the arrow that declares it, and the schema holds the field with its formula and the names held aside") {
    let s = try shop()
    s.bench.typeWords(s.customer, customerWords + ", and the average total of its orders")
    s.bench.sync(s.customer, answer: averageOrder)
    expectEqual(said(s, "averageOrder")?.formula?.text, "avg(orders.total)")
    expectEqual(TypeFormulaBook.names(inSchema: s.bench.schema(s.customer) ?? ""), ["averageOrder": ["orders": s.orders]])
    expectEqual(s.index.problem(with: try require(said(s, "averageOrder")?.formula), for: FormulaNamesKey([s.customer])), nil)
    expectEqual(s.bench.status(s.customer), .idle)
}

@MainActor private let formulaWordsCase4 = test("a value the model names as a person says it is kept by its key; the words that name no value are kept as they are, and the field stays") {
    let s = try shop()
    s.bench.typeWords(s.customer, customerWords + ", the average cost each of its orders, and its biggest order")
    let answer = #"""
    {"type": "object", "properties": {"name": {"type": "string"}, "region": {"type": "string", "enum": ["East", "West"]},
     "averageUnit": {"type": "number", "x-canvas-formula": "avg(orders.cost each)"},
     "biggest": {"type": "number", "x-canvas-formula": "max(orders.totl)"}}}
    """#
    s.bench.sync(s.customer, answer: answer)
    expectEqual(said(s, "averageUnit")?.formula?.text, "avg(orders.unit_price)")
    expectEqual(said(s, "biggest")?.formula?.text, "max(orders.totl)", "as it was written")
    expect(s.index.problem(with: try require(said(s, "biggest")?.formula), for: FormulaNamesKey([s.customer])) != nil, "and the engine says what is wrong with it")
    let written = try require(s.bench.schema(s.customer))
    expect(written.contains("\"biggest\""), written)
    expectEqual(s.bench.status(s.customer), .idle)
}

@MainActor private let formulaWordsCase5 = test("a formula the type has is sent as a person reads it, and the one the model sends back is the one the type had, letter for letter, with its names") {
    let s = try shop(customer: #"{"type": "object", "properties": {"name": {"type": "string"}}}"#, words: "A customer: its name")
    let writer = try require(s.editor.fieldDefiner)
    let schema = #"{"type": "object", "properties": {"name": {"type": "string"}, "averageUnit": {"type": "number", "x-canvas-formula": "avg(orders.unit_price)"}}}"#
    s.bench.typeWords(s.customer, "A customer: its name and the average cost each of its orders")
    s.bench.sync(s.customer, answer: schema)
    let kept = try require(writer.formula(ofField: "averageUnit", in: s.customer))
    expectEqual(kept.formula?.text, "avg(orders.unit_price)")
    s.bench.typeWords(s.customer, "A customer: its name, the average cost each of its orders and its phone")
    let before = try require(s.bench.schema(s.customer))
    let echoed = #"{"type": "object", "properties": {"name": {"type": "string"}, "averageUnit": {"type": "number", "x-canvas-formula": "avg(orders.cost each)"}, "phone": {"type": "string"}}}"#
    s.bench.sync(s.customer, answer: echoed)
    let sent = try require(s.bench.message(1))
    expect(sent.contains("\"x-canvas-formula\": \"avg(orders.cost each)\"") || sent.contains("\"x-canvas-formula\":\"avg(orders.cost each)\""), sent)
    expect(!sent.contains("orders.unit_price") && !sent.contains("$formulas"), sent)
    expectEqual(writer.formula(ofField: "averageUnit", in: s.customer), kept, "stays, its names with it")
    expect(try require(s.bench.schema(s.customer)).contains("phone"), before)
}

@MainActor private let formulaWordsCase6 = test("a formula the words don't touch stays letter for letter even when the model lays it out another way; one the words change is the model's, bound") {
    let s = try shop()
    let writer = try require(s.editor.fieldDefiner)
    s.bench.typeWords(s.customer, customerWords + ", and the average total of its orders")
    s.bench.sync(s.customer, answer: averageOrder)
    s.bench.typeWords(s.customer, customerWords + ", and the total of its orders")
    s.bench.sync(s.customer, answer: averageOrder.replacingOccurrences(of: "avg(orders.total)", with: "sum(orders.total)"))
    expectEqual(writer.formula(ofField: "averageOrder", in: s.customer).formula?.text, "sum(orders.total)")
    expectEqual(TypeFormulaBook.names(inSchema: s.bench.schema(s.customer) ?? ""), ["averageOrder": ["orders": s.orders]])
}

@MainActor private let formulaWordsCase7 = test("words that drop the formula leave the field a plain one and no names behind; a rename keeps the field's key and its formula") {
    let s = try shop()
    let writer = try require(s.editor.fieldDefiner)
    s.bench.typeWords(s.customer, customerWords + ", and the average total of its orders")
    s.bench.sync(s.customer, answer: averageOrder)
    s.bench.typeWords(s.customer, customerWords + ", and the typical order, called average order")
    let renamed = averageOrder.replacingOccurrences(of: #""averageOrder": {"#, with: #""averageOrder": {"title": "typical order", "#)
    s.bench.sync(s.customer, answer: renamed)
    expectEqual(writer.formula(ofField: "averageOrder", in: s.customer).formula?.text, "avg(orders.total)")
    expectEqual(TypeFormulaBook.names(inSchema: s.bench.schema(s.customer) ?? ""), ["averageOrder": ["orders": s.orders]])
    s.bench.typeWords(s.customer, customerWords + ", and the typical order, typed")
    s.bench.sync(s.customer, answer: renamed.replacingOccurrences(of: #", "x-canvas-formula": "avg(orders.total)""#, with: ""))
    expectEqual(writer.formula(ofField: "averageOrder", in: s.customer).formula, nil)
    expectEqual(TypeFormulaBook.names(inSchema: s.bench.schema(s.customer) ?? ""), [:])
    expect(try require(s.bench.schema(s.customer)).contains("averageOrder"))
}

@MainActor private let formulaWordsCase8 = test("a formula changed alone by hand asks for the words with the formula said as a person reads it, and a formula only written another way asks nothing") {
    let s = try shop()
    let writer = try require(s.editor.fieldDefiner)
    s.bench.typeWords(s.customer, customerWords + ", and the average total of its orders")
    s.bench.sync(s.customer, answer: averageOrder)
    let asked = s.bench.model.requests.count
    expect(writer.setFormula(KeptFormula(FormulaText("AVG( orders.total )", names: ["orders": s.orders])), ofField: "averageOrder", in: s.customer))
    s.bench.sync.commit(s.customer)
    s.bench.settle()
    expectEqual(s.bench.model.requests.count, asked, "the same formula, written another way")
    expect(writer.setFormula(KeptFormula(FormulaText("max(orders.total)", names: ["orders": s.orders])), ofField: "averageOrder", in: s.customer))
    s.bench.sync(s.customer, answer: "NO_CHANGE")
    let request = try require(s.bench.model.lastRequest)
    expectEqual(request.system, SchemaPrompts.system(.toPrompt, formulas: true))
    expect(request.system?.contains(SchemaPrompts.toPromptFormulas) == true)
    expect(s.bench.message(asked)?.contains("\"x-canvas-formula\": \"max(orders.total)\"") == true, s.bench.message(asked) ?? "")
    expect(s.bench.message(asked)?.contains("\"x-canvas-formula\": \"AVG( orders.total )\"") == true, "and the one before")
}

@MainActor private let formulaWordsCase9 = test("a row that leads to two types says both, and a value they share once") {
    let s = try shop()
    let refund = s.editor.addType(#"{"type": "object", "properties": {"total": {"type": "number"}, "reason": {"type": "string"}}}"#, words: "A refund: its total and why", title: "Refund")
    s.editor.addBond(refund, s.placedBy)
    s.bench.typeWords(s.customer, customerWords + ", and the average total of its orders")
    s.bench.sync(s.customer, answer: averageOrder)
    let message = try require(s.bench.message(0))
    let row = try require(message.split(separator: "\n").first { $0.hasPrefix("- orders (") }.map(String.init), message)
    expect(row.contains("Order") && row.contains("Refund"), row)
    expectEqual(row.components(separatedBy: "total (number)").count, 2, row)
    expect(row.contains("reason (text)") && row.contains("paid (yes or no)"), row)
}

@MainActor let formulaWordsTests = Suite("Type sync: formulas", [formulaWordsCase1, formulaWordsCase2, formulaWordsCase3, formulaWordsCase4, formulaWordsCase5, formulaWordsCase6, formulaWordsCase7, formulaWordsCase8, formulaWordsCase9])
