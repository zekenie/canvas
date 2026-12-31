import CanvasRPC
@_spi(Host) import Canvas
import CanvasTesting
import Formulas
import Foundation
import TestKit
import Titles
import Types

// `formulas: {…}` in `canvas draw`, on a type and on a shape that is none, and what a run's rows say formulas came to (`AgentFormulasPlugin`,
// Types). Over memos, which are types and instances as a note is. What a relationship's rows give a formula is CompositionTests'.

private let orderSchema = #"{"type": "object", "properties": {"price": {"type": "number"}, "count": {"type": "number"}, "placed": {"type": "string", "format": "date"}, "tags": {"type": "array", "items": {"type": "string"}}}}"#

/// An editor with a type Order, and memos of it.
@MainActor private func orders(_ schema: String = orderSchema, extra: [any CanvasPlugin] = []) throws -> CanvasEditor {
    let editor = try typeNamesEditor(formulas: true, extra: extra)
    editor.addType("Order", schema: schema)
    return editor
}

@MainActor private func fields(of title: String, in editor: CanvasEditor) -> [ChainField] {
    editor.shape(called: title)?[TypeSchemaProperty.self].flatMap { ChainLevel(schema: $0.text) }?.fields ?? []
}

/// Each field of the type with its JSON Schema type and its formula, in order: `total number price * count`.
@MainActor private func said(_ title: String, in editor: CanvasEditor) -> [String] {
    fields(of: title, in: editor).map { [$0.name, $0.schema["type"]?.string ?? "?", $0.formula?.text].compactMap { $0 }.joined(separator: " ") }
}

@MainActor private func dids(_ result: JSON) -> [String] { result["changes"]?.arrayValue?.compactMap { $0["did"]?.stringValue } ?? [] }
private func computed(_ result: JSON, _ row: Int = 0) -> JSON? { result["changes"]?.arrayValue?[row]["computed"] }
private func messages(_ result: JSON) -> [String] { result["warnings"]?.arrayValue?.compactMap { $0["message"]?.stringValue } ?? [] }

/// How many editors have been made over the file: the one it is open in, and one for each copy a run is drawn on.
@MainActor private final class Copies {
    var made = 0
}

@MainActor private final class CopySeen {
    init(_ editor: CanvasEditor, in copies: Copies) { copies.made += 1 }
}

extension CopySeen: EditorService {}

@MainActor let formulaDrawTests = Suite("Formulas in canvas draw", [
    test("a formula goes in the field it names and the rest of the type stays; a name it has no field for becomes one, of the kind the formula comes to") {
        let editor = try orders()
        let result = try drawn(#"memo "Order" formulas: {"count": "1 + 1", "total": "price * count", "due": "placed", "late": "total > 5", "label": "'No. ' & count"}"#, on: editor)
        expectEqual(dids(result), ["updated"])
        expectEqual(messages(result), [])
        expectEqual(said("Order", in: editor), ["price number", "count number 1 + 1", "placed string", "tags array", "total number price * count", "due string placed",
                                                "late boolean total > 5", "label string 'No. ' & count"], "the new ones last, in the order written")
        expectEqual(fields(of: "Order", in: editor).first { $0.name == "due" }?.schema["format"]?.string, "date", "a day stays a day")
        expectEqual(dids(try drawn(#"memo "Order" formulas: {"total": "price * count"}"#, on: editor)), ["unchanged"])
        expectEqual(said("Order", in: editor).count, 8, "what a statement doesn't name stays")
        editor.undo()
        expectEqual(said("Order", in: editor), ["price number", "count number", "placed string", "tags array"], "one step")
    },
    test("null takes a formula off and the field stays; a value typed before a formula stays typed") {
        let editor = try orders()
        _ = try drawn("memo \"Order\" formulas: {\"count\": \"2\"}\nmemo \"A\" is: \"Order\" fieldValues: {\"price\": 3}", on: editor)
        expectEqual(dids(try drawn(#"memo "Order" formulas: {"count": null}"#, on: editor)), ["updated"])
        expectEqual(said("Order", in: editor), ["price number", "count number", "placed string", "tags array"])
        expectEqual(dids(try drawn(#"memo "Order" formulas: {"count": null}"#, on: editor)), ["unchanged"])
        _ = try drawn(#"memo "Order" formulas: {"price": "10"}"#, on: editor)
        expectEqual(editor.shape(called: "A")?[FieldValuesProperty.self]?.values, ["price": 3])
    },
    test("a field is found by its key, then by what it is called; a new one keeps the key it is written with, or takes its name as words do") {
        let editor = try orders(#"{"properties": {"unit_price": {"type": "number"}, "t1": {"type": "number", "title": "Total due"}}}"#)
        _ = try drawn(#"memo "Order" formulas: {"unit price": "1", "total due": "2", "net_total": "3", "Days left": "4"}"#, on: editor)
        expectEqual(said("Order", in: editor), ["unit_price number 1", "t1 number 2", "net_total number 3", "daysLeft number 4"])
    },
    test("schema: and formulas: on one line: the schema first, the formulas in it; drawn again it is unchanged") {
        let editor = try typeNamesEditor(formulas: true)
        let script = #"memo "Order" schema: "{\"type\": \"object\", \"properties\": {\"price\": {\"type\": \"number\"}}}" formulas: {"double": "price * 2"}"#
        expectEqual(dids(try drawn(script, on: editor)), ["created"])
        expectEqual(said("Order", in: editor), ["price number", "double number price * 2"])
        let text = editor.shape(called: "Order")?[TypeSchemaProperty.self]
        expectEqual(dids(try drawn(script, on: editor)), ["unchanged"])
        expectEqual(editor.shape(called: "Order")?[TypeSchemaProperty.self], text)
        let turned = #"memo "Order" formulas: {"double": "price * 2"} schema: "{\"type\": \"object\", \"properties\": {\"price\": {\"type\": \"number\"}}}""#
        expectEqual(dids(try drawn(turned, on: editor)), ["unchanged"], "whichever is written first")
    },
    test("a formula that can't be read is refused with where it is, every mistake of the script together, and nothing is drawn") {
        let editor = try orders()
        let before = editor.document
        let one = try refused(#"memo "Order" formulas: {"total": "price * (count"}"#, on: editor)
        expectEqual(one["reason"], "bad_formula")
        expectEqual(one["statement"], "price * (count", "the column counts in the formula")
        expect(one["column"] != nil && one["length"] != nil, one.compactText)
        let all = try refused("memo \"New\"\nmemo \"Order\" formulas: {\"a\": \"1 +\", \"b\": \"2 2\"}\nmemo \"Order\" text: \"x\"", on: editor)
        expectEqual(all["errors"]?.arrayValue?.compactMap { $0["reason"]?.stringValue }, ["bad_formula", "bad_formula", "duplicate"])
        expectEqual(all["errors"]?.arrayValue?.compactMap { $0["line"]?.numberValue }, [2, 2, 3])
        expectEqual(editor.document, before)
    },
    test("what a formula has no place on is refused with what to do: a name that is no value's, a value that is no formula, a field of several values") {
        let editor = try orders()
        @MainActor func reason(_ script: String) throws -> [String?] {
            let error = try refused(script, on: editor)
            return ["reason", "message", "hint"].map { error[$0]?.stringValue }
        }
        expectEqual(try reason(#"memo "Order" formulas: {"$color": "1"}"#)[0], "invalid_value")
        expectEqual(try reason(#"memo "Order" formulas: {"…": "1"}"#)[0], "invalid_value")
        expectEqual(try reason(#"memo "Order" formulas: {"total": 3}"#), ["invalid_value", #""Order": total: 3 is no formula"#, #"write it as text: "total": "avg(orders.total)""#])
        expectEqual(try reason(#"memo "Order" formulas: "price""#)[0], "invalid_value")
        expectEqual(try reason(#"memo "Order" formulas: {"tags": "price"}"#)[0], "invalid_value")
        expectEqual(try reason(#"memo "Loose" formulas: {"cost": "sum("}"#)[0], "bad_formula", "on a shape of no type too")
    },
    test("on a shape that is no type it is that shape's alone: kept by what it names, beside its others, and null takes it off") {
        let editor = try orders()
        let script = "memo \"Budget\" fieldValues: {\"limit\": 4000}\nmemo \"Venue\" below \"Budget\" formulas: {\"Deposit paid\": \"{\\\"Budget\\\"}.limit / 2\", \"tip\": \"deposit paid / 10\"}"
        expectEqual(computed(try drawn(script, on: editor, dryRun: true), 1), ["depositPaid": 2000, "tip": 200])
        let result = try drawn(script, on: editor)
        expectEqual(dids(result), ["created", "created"])
        expectEqual(messages(result), [])
        let budget = try require(editor.shape(called: "Budget")), kept = try require(editor.shape(called: "Venue")?[FormulasProperty.self])
        expectEqual(kept, ShapeFormulas(["depositPaid": KeptFormula(FormulaText(#"{"Budget"}.limit / 2"#, names: ["Budget": budget.id])),
                                         "tip": KeptFormula(FormulaText("deposit paid / 10"))]))
        expectEqual(dids(try drawn(#"memo "Venue" formulas: {"deposit paid": "{\"Budget\"}.limit / 2"}"#, on: editor)), ["unchanged"], "by what it is called")
        expectEqual(dids(try drawn(#"memo "Venue" formulas: {"tip": null, "gone": null}"#, on: editor)), ["updated"])
        expectEqual(editor.shape(called: "Venue")?[FormulasProperty.self]?.bySlot.keys.sorted(), ["depositPaid"])
        editor.undo()
        expectEqual(editor.shape(called: "Venue")?[FormulasProperty.self], kept, "one step")
    },
    test("a shape's own formula takes the place of what was typed there, but not of what its statement types; and stands over its type's") {
        let editor = try orders()
        _ = try drawn(#"memo "Order" formulas: {"total": "price * count"}"#, on: editor)
        _ = try drawn(#"memo "A" is: "Order" fieldValues: {"price": 3, "count": 2, "total": 9}"#, on: editor)
        let given = #"memo "A" formulas: {"total": "price * count * 2"}"#
        expectEqual(computed(try drawn(given, on: editor, dryRun: true)), ["total": 12])
        _ = try drawn(given, on: editor)
        expectEqual(editor.shape(called: "A")?[FieldValuesProperty.self]?.values, ["price": 3, "count": 2])
        let both = #"memo "A" formulas: {"total": "price"} fieldValues: {"total": 1}"#
        _ = try drawn(both, on: editor)
        expectEqual(editor.shape(called: "A")?[FieldValuesProperty.self]?.values, ["price": 3, "count": 2, "total": 1], "the typed one shows, and the formula waits under it")
        expectEqual(editor.shape(called: "A")?[FormulasProperty.self]?["total"]?.formula?.text, "price")
        expectEqual(dids(try drawn(both, on: editor)), ["unchanged"])
    },
    test("a value written over a shape's own formula is kept, with a warning; null puts the answer back") {
        let editor = try orders()
        _ = try drawn(#"memo "Trip" fieldValues: {"nights": 3} formulas: {"cost": "nights * 90"}"#, on: editor)
        let typed = try drawn(#"memo "Trip" fieldValues: {"cost": 100}"#, on: editor)
        expectEqual(typed["warnings"]?.arrayValue, [["line": 1, "message": #""Trip": it has a formula of its own for "cost", and this value stands in the answer's place"#,
                                                     "severity": "warning", "attribute": "fieldValues", "hint": "leave cost out; null puts the answer back"]])
        let null = #"memo "Trip" fieldValues: {"cost": null}"#
        expectEqual(computed(try drawn(null, on: editor, dryRun: true)), ["cost": 270])
        let back = try drawn(null, on: editor)
        expectEqual(messages(back), [])
        expectEqual(editor.shape(called: "Trip").flatMap { editor.fieldBook?.shown(of: $0) }?.values.values, ["nights": 3, "cost": 270])
    },
    test("a name nothing has is drawn with a warning that says what is near, again each run; the name drawn, the warning goes") {
        let editor = try orders()
        let script = #"memo "Order" formulas: {"total": "prise * 2"}"#
        for did in ["updated", "unchanged"] {
            let result = try drawn(script, on: editor)
            expectEqual(dids(result), [did])
            let warning = result["warnings"]?.arrayValue?.first
            expectEqual(warning?["message"], #""Order": total: Nothing is called “prise”."#)
            expectEqual(warning?["hint"], "did you mean price?")
            expectEqual(warning?["attribute"], "formulas")
        }
        expectEqual(said("Order", in: editor).last, "total number prise * 2")
        expectEqual(messages(try drawn(#"memo "Order" formulas: {"total": "price * 2"}"#, on: editor)), [])
    },
    test("a slip that only shows on a shape is warned of as one its names show is: on the type, whatever the run draws of it, and on a shape's own formula") {
        let editor = try orders(), count = #"count({:is-a(\"Order\")}[price > mostEver])"#
        let customer = #"memo "Customer" below "Order" schema: "{\"properties\": {\"mostEver\": {\"type\": \"number\"}}}""#
        func warnings(_ result: JSON) -> [[String: JSON?]] {
            (result["warnings"]?.arrayValue ?? []).map { ["line": $0["line"], "message": $0["message"], "attribute": $0["attribute"], "hint": $0["hint"]] }
        }
        func said(_ line: Double, _ name: String) -> [[String: JSON?]] {
            [["line": .number(line), "message": .string("\"\(name)\": above: An Order has no “mostEver”."), "attribute": "formulas", "hint": "did you mean me.mostEver?"]]
        }
        let alone = customer + #" formulas: {"above": ""# + count + #""}"#
        let order = "memo \"O\" is: \"Order\" fieldValues: {\"price\": 3}\n"
        expectEqual(warnings(try drawn(order + alone, on: editor, dryRun: true)), [], "no customer to work it out on")
        _ = try drawn(order + alone, on: editor)
        // A real run says what came late once the app has answered; a dry one, off its copy, is what it says here.
        let script = alone + "\nmemo \"C\" is: \"Customer\" fieldValues: {\"mostEver\": 2}"
        for _ in 0..<2 {
            let result = try drawn(script, on: editor, dryRun: true)
            expectEqual(warnings(result), said(1, "Customer"))
            expectEqual(computed(result)?["above"]?["blank"], 1)
            _ = try drawn(script, on: editor)
        }
        expectEqual(warnings(try drawn("memo \"C\"\nmemo \"Customer\"", on: editor, dryRun: true)), said(2, "Customer"), "a run that says nothing of its formulas")
        let own = "memo \"Far\" below \"Customer\" fieldValues: {\"mostEver\": 1} formulas: {\"above\": \"" + count + "\"}"
        expectEqual(warnings(try drawn(own, on: editor, dryRun: true)), said(1, "Far"))
        expectEqual(warnings(try drawn(own.replacing("> mostEver", with: "> me.mostEver"), on: editor, dryRun: true)), [])
        // What the names alone show is said once, as it is written.
        let slip = own.replacing("price > mostEver", with: "prise > 2")
        expectEqual(warnings(try drawn(slip, on: editor, dryRun: true)).count, 1)
    },
    test("a value written where a formula gives one is kept, with a warning; null puts the answer back") {
        let editor = try orders()
        _ = try drawn("memo \"Order\" formulas: {\"total\": \"price * 2\"}\nmemo \"A\" is: \"Order\" fieldValues: {\"price\": 3}", on: editor)
        let over = try drawn(#"memo "A" fieldValues: {"total": 1}"#, on: editor)
        expectEqual(messages(over), [#""A": a formula of Order gives "total", and this value stands in the answer's place"#])
        expectEqual(editor.shape(called: "A")?[FieldValuesProperty.self]?.values, ["price": 3, "total": 1])
        expectEqual(messages(try drawn(#"memo "A" fieldValues: {"total": null}"#, on: editor)), [])
    },
    test("a dry run says what the formulas would come to: a shape's answers by key with blanks left out, a type's by how many, how many blank, and the first five by title") {
        let editor = try orders()
        let names = ["G", "B", "A", "F", "E", "D", "C"]
        let script = #"memo "Order" formulas: {"total": "price * count", "late": "price > 4"}"# + "\n"
            + names.enumerated().map { #"memo "\#($1)" below "\#($0 == 0 ? "Order" : names[$0 - 1])" is: "Order" fieldValues: {"price": \#($0), "count": 2}"# }.joined(separator: "\n") + "\nmemo \"H\" right of \"C\" is: \"Order\""
        let before = editor.document
        let result = try drawn(script, on: editor, dryRun: true)
        expectEqual(editor.document, before)
        expectEqual(computed(result, 1), ["total": 0, "late": false])
        expectEqual(computed(result, 7), ["total": 12, "late": true])
        expectEqual(computed(result, 8), nil, "every answer blank")
        let total = computed(result)?["total"]
        expectEqual(total?["shapes"], 8)
        expectEqual(total?["blank"], 1)
        expectEqual(total?["first"]?.arrayValue?.compactMap { $0["title"]?.stringValue }, ["A", "B", "C", "D", "E"])
        expectEqual(total?["first"]?.arrayValue?.first, ["title": "A", "answer": 4])
        expectEqual(computed(try drawn(#"memo "A" text: "x""#, on: try orders(), dryRun: true)), nil, "a file with no formula says nothing of them")
    },
    test("a run is drawn on a copy of the file for what its formulas come to only where it draws something that has one") {
        let copies = Copies()
        let editor = try typeNamesEditor(formulas: true, extra: [Contributor(id: "copies") { $0.service { editor in CopySeen(editor, in: copies) } }])
        editor.addType("Order", schema: orderSchema)
        _ = try drawn(#"memo "Order" formulas: {"total": "price * count"}"#, on: editor)
        _ = try drawn("memo \"A\" below \"Order\" is: \"Order\" fieldValues: {\"price\": 2}\nmemo \"Plain\" below \"A\"\nmemo \"Own\" below \"Plain\" formulas: {\"rate\": \"2 * 3\"}", on: editor)
        @MainActor func made(_ script: String) throws -> Int {
            let before = copies.made
            _ = try drawn(script, on: editor, dryRun: true)
            return copies.made - before
        }
        expectEqual(try made(#"memo "Plain" text: "x""#), 0, "a file of formulas, and none of them here")
        expectEqual(try made("memo \"New\" below \"Plain\"\nslab \"S\" below \"New\""), 0)
        expectEqual(try made(#"memo "A" text: "x""#), 1, "of a type that gives one")
        expectEqual(try made(#"memo "Order" text: "x""#), 1, "the type itself")
        expectEqual(try made(#"memo "Own" text: "x""#), 1, "one of its own")
        expectEqual(try made(#"memo "New" below "Plain" is: "Order""#), 1)
    },
    test("a shape whose own values a formula can't use says so in its problems") {
        let editor = try orders(#"{"properties": {"price": {"type": "string"}, "total": {"type": "number"}}}"#)
        let result = try drawn("memo \"Order\" formulas: {\"total\": \"price * 2\"}\nmemo \"A\" is: \"Order\" fieldValues: {\"price\": \"soon\"}", on: editor, dryRun: true)
        let problems = result["changes"]?.arrayValue?[1]["problems"]?.arrayValue ?? []
        expectEqual(problems.count, 1, result.compactText)
        expectEqual(problems.first?["field"], "total")
        expectEqual(computed(result, 1), nil)
    },
    test("canvas kinds says formulas: of every kind whose shapes hold values") {
        let editor = try typeNamesEditor(formulas: true)
        let kinds = try kindsListed(in: editor.registry).arrayValue ?? []
        func attribute(_ kind: String) -> JSON? { kinds.first { $0["kind"]?.stringValue == kind }?["attributes"]?["formulas"] }
        expect(attribute("memo")?.compactText.contains("a formula for each value; on a type, for every shape of it") == true, attribute("memo")?.compactText ?? "none")
        expectEqual(kinds.compactMap { $0["attributes"]?["formulas"] == nil ? nil : $0["kind"]?.stringValue }, kinds.compactMap { $0["attributes"]?["fieldValues"] == nil ? nil : $0["kind"]?.stringValue })
    },
    test("null where there is no formula to take off says so: no field called that, or one a type it builds on fills") {
        let editor = try orders()
        _ = try drawn(#"memo "Order" formulas: {"total": "price * 2"}"#, on: editor)
        _ = try drawn(#"memo "Rush" is: "Order" schema: "{}""#, on: editor)
        let result = try drawn(#"memo "Rush" formulas: {"total": null, "price": null, "gone": null}"#, on: editor)
        expectEqual(dids(result), ["unchanged"])
        expectEqual(messages(result), [#""Rush": total: Order gives that formula, so it stays"#, #""Rush": gone: it has no field called that, so nothing was taken off"#])
        expectEqual(try drawn(#"memo "Order" formulas: {"totl": null}"#, on: editor)["warnings"]?.arrayValue?.first?["hint"], "its formulas fill total")
    },
    test("two spellings of one field in one object are refused, and so is one written twice: neither formula wins") {
        let editor = try orders()
        let error = try refused(#"memo "Order" formulas: {"net total": "1", "netTotal": "2", "due": "1", "due": null}"#, on: editor)
        expectEqual(error["errors"]?.arrayValue?.compactMap { $0["message"]?.stringValue },
                    [#""Order": "net total" and "netTotal" are one value, netTotal, given two formulas"#, #""Order": due is given two formulas"#])
        expectEqual(said("Order", in: editor).count, 4)
    },
    test("a shape's own are held to the same: two names of one refused, null for nothing said, a name that is another's now meaning that") {
        let editor = try orders()
        _ = try drawn(#"memo "Order" formulas: {"total": "price * 2"}"#, on: editor)
        expectEqual(try refused(#"memo "Venue" formulas: {"net total": "1", "netTotal": "2"}"#, on: editor)["message"], #""Venue": "net total" and "netTotal" are one value, netTotal, given two formulas"#)
        let nulls = try drawn(#"memo "Venue" is: "Order" formulas: {"total": null, "gone": null, "price": null}"#, on: editor)
        expectEqual(messages(nulls), [#""Venue": total: a type of it gives that formula, so it stays"#, #""Venue": gone: it has no value called that, so nothing was taken off"#])
        _ = try drawn("memo \"Rate\" below \"Venue\" fieldValues: {\"price\": 7}\nmemo \"Bill\" below \"Rate\" formulas: {\"rate\": \"{'Rate'}.price\"}", on: editor)
        _ = try drawn(#"memo "Rate" title: "Old rate""#, on: editor)
        _ = try drawn(#"memo "Rate" below "Bill" fieldValues: {"price": 9}"#, on: editor)
        let again = #"memo "Bill" formulas: {"rate": "{'Rate'}.price"}"#
        expectEqual(computed(try drawn(again, on: editor, dryRun: true)), ["rate": 9])
        expectEqual([dids(try drawn(again, on: editor)), dids(try drawn(again, on: editor))], [["updated"], ["unchanged"]])
    },
    test("a formula for a field of a type it builds on is in that field as that type says it, found by its key or what it is called, in one run or two") {
        let base = #"memo "Order" schema: "{\"properties\": {\"size\": {\"enum\": [\"S\", \"L\"], \"description\": \"how big\"}, \"t1\": {\"type\": \"number\", \"title\": \"Total due\"}, \"to\": {\"type\": \"object\", \"properties\": {\"a\": {\"type\": \"string\"}}}}}" formulas: {"t1": "1"}"#
        let rush = #"memo "Rush" right of "Order" is: "Order" formulas: {"size": "'S'", "Total due": "2"}"#
        for runs in [[base + "\n" + rush + #" schema: "{}""#], [base, #"memo "Rush" right of "Order" schema: "{}" is: "Order""#, rush]] {
            let editor = try typeNamesEditor(formulas: true)
            for run in runs { _ = try drawn(run, on: editor) }
            expectEqual(said("Rush", in: editor), ["size ? 'S'", "t1 number 2"])
            let size = fields(of: "Rush", in: editor).first?.schema
            expectEqual(size?["description"]?.string, "how big")
            expectEqual(size?["enum"]?.elements?.compactMap(\.string), ["S", "L"])
            expectEqual(said("Order", in: editor), ["size ?", "t1 number 1", "to object"])
            expectEqual(dids(try drawn(rush, on: editor)), ["unchanged"])
            let row = try drawn(#"memo "R" is: "Rush""#, on: editor, dryRun: true)
            expectEqual(computed(row), ["size": "S", "t1": 2])
            expectEqual(try refused(#"memo "Rush" formulas: {"to": "1"}"#, on: editor)["reason"], "invalid_value")
        }
    },
    test("a name goes on meaning the shape it meant while nothing else is called so, and what is called so now once something is") {
        let editor = try orders()
        _ = try drawn("memo \"Rate\" is: \"Order\" fieldValues: {\"price\": 7}\nmemo \"Bill\" below \"Rate\" schema: \"{}\"\nmemo \"B\" below \"Bill\" is: \"Bill\"", on: editor)
        let script = #"memo "Bill" formulas: {"rate": "{'Rate'}.price"}"#
        _ = try drawn(script, on: editor)
        @MainActor func rate() throws -> JSON? { computed(try drawn(#"memo "B""#, on: editor, dryRun: true))?["rate"] }
        expectEqual(try rate(), 7)
        _ = try drawn(#"memo "Rate" title: "Old rate""#, on: editor)
        expectEqual(dids(try drawn(script, on: editor)), ["unchanged"])
        expectEqual(try rate(), 7)
        _ = try drawn(#"memo "Rate" is: "Order" fieldValues: {"price": 9}"#, on: editor)
        expectEqual(try rate(), 7, "the formula is as it was until it is written again")
        expectEqual(dids(try drawn(script, on: editor)), ["updated"])
        expectEqual(try rate(), 9)
        expectEqual(dids(try drawn(script, on: editor)), ["unchanged"])
    },
    test("a type's row says what its formulas have wrong on its shapes, whether or not the run draws one of them") {
        let editor = try orders(#"{"properties": {"price": {"type": "string"}}}"#)
        _ = try drawn("memo \"A\" is: \"Order\" fieldValues: {\"price\": \"soon\"}\nmemo \"B\" below \"A\" is: \"Order\"", on: editor)
        let result = try drawn(#"memo "Order" formulas: {"double": "price * 2", "a": "b + 1", "b": "a + 1"}"#, on: editor, dryRun: true)
        let double = computed(result)?["double"]
        expectEqual(double?["blank"], 2)
        expectEqual(double?["wrong"], [["title": "A", "message": "“soon” isn’t a number."]])
        expectEqual(computed(result)?["a"]?["wrong"]?.arrayValue?.count, 2, "a loop among its own")
    },
    test("a query in braces that tests a value formulas work out says where the test goes; one that tests a typed value, or a value some type has typed, is let be") {
        let editor = try orders()
        _ = try drawn(#"memo "Order" formulas: {"total": "price * count"}"#, on: editor)
        @MainActor func said(_ query: String) throws -> [String?] {
            let text = JSON.string("count({" + query + "})").compactText
            let warning = try drawn("memo \"Order\" formulas: {\"big\": \(text)}", on: editor)["warnings"]?.arrayValue?.first
            return [warning?["message"]?.stringValue, warning?["hint"]?.stringValue]
        }
        let after = #""Order": big: “total” is tested after the braces."#
        expectEqual(try said(#":is-a("Order")[fieldValues.total>60]"#), [after, #"did you mean {:is-a("Order")}[total > 60]?"#])
        expectEqual(try said("[fieldValues.total!=late]"), [after, "did you mean {*}[total != 'late']?"])
        expectEqual(try said(#"[fieldValues.total]:is-a("Order")"#), [after, "find the shapes in braces, then test “total” in brackets after them"])
        expectEqual(try said(#":is-a("Order")[fieldValues.price>60]"#), [nil, nil])
        _ = try drawn(#"memo "Bill" below "Order" schema: "{\"properties\": {\"total\": {\"type\": \"number\"}}}""#, on: editor)
        expectEqual(try said(#":is-a("Bill")[fieldValues.total>60]"#), [nil, nil])
    },
    test("a query in braces that tests a value by its bare name says where the test goes, for a value that is typed too, and says nothing of a name no shape has") {
        let editor = try orders(#"{"properties": {"price": {"type": "number"}}}"#)
        _ = try drawn(#"memo "A" is: "Order" fieldValues: {"price": 9}"#, on: editor)
        @MainActor func said(_ query: String) throws -> [String?] {
            let text = JSON.string("count({" + query + "})").compactText
            let warning = try drawn("memo \"Order\" formulas: {\"big\": \(text)}", on: editor)["warnings"]?.arrayValue?.first
            return [warning?["message"]?.stringValue, warning?["hint"]?.stringValue]
        }
        let value = try said(#":is-a("Order")[price > 60]"#), none = try said(#":is-a("Order")[nothing > 60]"#)
        expect(value[0]?.hasSuffix("No kind has an attribute price.") == true, "\(value)")
        expectEqual(value[1], #"did you mean {:is-a("Order")}[price > 60]?"#)
        expect(none[0]?.hasSuffix("No kind has an attribute nothing.") == true, "\(none)")
        expectEqual(none[1], nil)
    },
    test("a property's many slots are written under formulas: as the property's, on a shape that takes them and never as values of it") {
        let editor = try orders(extra: [PicksPlugin()])
        let script = #"slab "Page" formulas: {"$pick:a": "1 + 1"}"#
        expectEqual(computed(try drawn(script, on: editor, dryRun: true)), ["$pick:a": 2])
        expectEqual(messages(try drawn(script, on: editor)), [])
        let page = try require(editor.shape(called: "Page"))
        expectEqual(page[FormulasProperty.self]?.bySlot.keys.sorted(), ["$pick:a"])
        expectEqual(page[FieldValuesProperty.self], nil)
        expectEqual(editor.formulaProperty(named: "pick", on: page), nil, "no name says one of many")
        @MainActor func reason(_ script: String) throws -> [String?] {
            let error = try refused(script, on: editor)
            return ["reason", "message"].map { error[$0]?.stringValue }
        }
        expectEqual(try reason(#"slab "Page" formulas: {"cost": "1"}"#), ["invalid_value", #""Page": cost: it holds no values, so a formula has nothing to fill"#])
        expectEqual(try reason(#"slab "Page" formulas: {"$pick": "1"}"#)[0], "invalid_value")
        expectEqual(try reason(#"memo "Order" formulas: {"$pick:a": "1"}"#)[0], "invalid_value", "no type gives one")
        _ = try drawn(#"memo "Loose""#, on: editor)
        expectEqual(try reason(#"memo "Loose" formulas: {"$pick:a": "1"}"#)[0], "invalid_value", "its kind takes none")
        expectEqual(dids(try drawn(#"slab "Page" formulas: {"$pick:a": null}"#, on: editor)), ["updated"])
        expectEqual(editor.shape(called: "Page")?[FormulasProperty.self], nil)
    },
    test("on a shape with values of its own, one of a property's many slots is no value by any name, in any order") {
        let editor = try orders(extra: [PicksPlugin(onMemos: true)])
        _ = try drawn(#"memo "Van" formulas: {"$pick:a": "1 + 1", "size": "4", "cost": "3"}"#, on: editor)
        @MainActor func van() throws -> AnyShapeRecord { try require(editor.shape(called: "Van")) }
        expectEqual(try van()[FieldOrderProperty.self], ["size", "cost"])
        expectEqual(editor.fieldBook?.own(of: try van()).map(\.field.name), ["size", "cost"])
        _ = try drawn(#"memo "Van" formulas: {"pick a": "5"}"#, on: editor)
        expectEqual(try van()[FormulasProperty.self]?["$pick:a"]?.formula?.text, "1 + 1")
        expectEqual(try van()[FormulasProperty.self]?.bySlot.count, 4, "a value of its own came to be called that")
    },
    test("a property's slot is written on a shape that holds no values, and a value is not") {
        let editor = try orders(extra: [PicksPlugin()])
        _ = try drawn(#"slab "Page""#, on: editor)
        let page = try require(editor.shape(called: "Page")).id, writer = try require(editor.fieldWriter)
        expect(writer.writeOwnFormula("2 + 3", ofValue: "$pick:a", on: page, isDone: true))
        expectEqual(editor.shape(called: "Page")?[FormulasProperty.self]?["$pick:a"]?.formula?.text, "2 + 3")
        expect(writer.writeOwnFormula("7", ofValue: "$pick:a", on: page, isDone: true), "a number is a formula there, with no value to be")
        expectEqual(writer.held("$pick:a", of: page), HeldValue(formula: KeptFormula(FormulaText("7"))))
        expectEqual(editor.shape(called: "Page")?[FieldValuesProperty.self], nil)
        expect(!writer.writeOwnFormula("1", ofValue: "cost", on: page, isDone: true), "no value to give it")
        expect(writer.writeOwnFormula("", ofValue: "$pick:a", on: page, isDone: true))
        expectEqual(editor.shape(called: "Page")?[FormulasProperty.self], nil)
    },
])

/// What says a slab keeps a formula for many things, though it holds no values.
private enum Picked: ShapeProperty {
    static let key: PropertyKey = "picked"
    static var defaultValue: String? { nil }
}

private struct Picks: FormulaTarget {
    static let name = "pick"
    static let hasManySlots = true
    static let holdsSeveral = true
    func typed(on _: AnyShapeRecord) -> FormulaValue? { nil }
    func problem(with _: FormulaValue) -> FormulaProblem? { nil }
}

private struct PicksPlugin: CanvasPlugin {
    var onMemos = false
    var id: PluginID { "picks" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.declare(Picked.self)
        registrar.optIn(Slab.self, to: Picked.self)
        if onMemos { registrar.optIn(Memo.self, to: Picked.self) }
        registrar.optIn(Slab.self, to: FormulasProperty.self)
        registrar.forShapes(holding: Picked.self) { $0.takesFormula(Picks()) }
    }
}
