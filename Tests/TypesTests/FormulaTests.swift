@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Draw
import Foundation
import Formulas
import LanguageModels
import Queries
import TestKit
import Titles
import Types
import Validation

// A type's fields can hold a formula (`x-canvas-formula`, a draft of one beside it), and what the shapes its names mean by id is
// held aside in the schema's `$formulas`. Reading it in the chain, what a field with one is not (needed, filled by the model),
// the edit of a schema's text that sets it, the writer that uses it and the trouble the type's JSON says of it. What the names
// of a list of types are is `formulaNamesTests`'.

private func id(_ n: Int) -> ShapeID { ShapeID(UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))!) }

@MainActor private func level(_ text: String) throws -> ChainLevel { try require(ChainLevel(schema: text)) }

@MainActor private func field(_ name: String, in text: String) throws -> ChainField {
    try require(level(text).fields.first { $0.name == name })
}

private func kept(_ text: String, _ names: [String: Int] = [:], draft: String? = nil) -> KeptFormula {
    KeptFormula(FormulaText(text, names: names.mapValues(id)), draft: draft)
}

@MainActor private func schema(_ editor: CanvasEditor, _ type: ShapeID) -> String { editor.document[type]?[TypeSchemaProperty.self]?.text ?? "" }

@MainActor private func formulaEditor(more: [any CanvasPlugin] = []) throws -> CanvasEditor {
    try typeEditor(more: [FormulasPlugin(), TypeFormulasPlugin()] + more)
}

private struct Shelf: ChainCatalog {
    var nodes: [ShapeID: ChainNode] = [:]
    func node(_ id: ShapeID) -> ChainNode? { nodes[id] }
}

@MainActor let formulaKeywordTests = Suite("Formula keyword", [
    test("a field of a kind that takes one says its formula, its names from the type's $formulas and its draft; $formulas is no field") {
        let text = """
        {"type": "object", "properties": {
          "name": {"type": "string", "x-canvas-formula": "upper(first)"},
          "averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)", "x-canvas-draft": "avg(orders."},
          "due": {"type": "string", "format": "date", "x-canvas-formula": "today"},
          "done": {"type": "boolean", "x-canvas-formula": "count(tasks) = 0"},
          "region": {"type": "string", "enum": ["East", "West"], "x-canvas-formula": "if(x, 'East')"},
          "$formulas": {"const": {"averageOrder": {"names": {"orders": "\(id(7).rawValue.uuidString)"}}}}
        }}
        """
        let read = try level(text)
        expectEqual(read.fields.map(\.name), ["name", "averageOrder", "due", "done", "region"])
        expectEqual(read.fields[0].formula, FormulaText("upper(first)"))
        expectEqual(read.fields[1].formula, FormulaText("avg(orders.total)", names: ["orders": id(7)]))
        expectEqual(read.fields[1].draft, "avg(orders.")
        expectEqual(read.fields[2...4].map { $0.formula?.text }, ["today", "count(tasks) = 0", "if(x, 'East')"])
        expectEqual(read.fields.map { $0.draft }, [nil, "avg(orders.", nil, nil, nil])
        expectEqual(read.directives.map(\.key), ["formulas"])
    },
    test("on a field of any other kind the keyword does nothing: a list, a group, another type's fields, an either, a schema no row can show") {
        let other = id(9)
        let text = """
        {"type": "object", "required": ["tags", "address", "owner", "either", "weird"], "properties": {
          "tags": {"type": "array", "items": {"type": "string"}, "x-canvas-formula": "a", "x-canvas-draft": "b"},
          "address": {"type": "object", "properties": {"city": {"type": "string"}}, "x-canvas-formula": "a"},
          "owner": {"$ref": "\(SchemaReferences.uri(of: other))", "x-canvas-formula": "a"},
          "either": {"anyOf": [{"type": "string"}, {"type": "number"}], "x-canvas-formula": "a"},
          "weird": {"x-canvas-formula": "a"},
          "plain": {"type": "string", "x-canvas-formula": "a"}
        }}
        """
        let read = try level(text)
        expectEqual(read.fields.map { $0.formula != nil }, [false, false, false, false, false, true])
        expectEqual(read.fields.map { $0.draft }, [nil, nil, nil, nil, nil, nil])
        expectEqual(read.fields.map(\.isRequired), [true, true, true, true, true, false], "a field that takes none stays as needed as it was")
        expect(read.fields[0].schema["x-canvas-formula"] != nil, "the schema is kept as written")
    },
    test("a formula that is no text, or only spaces, says none; a field that holds itself takes none") {
        let read = try level(#"{"properties": {"a": {"type": "string", "x-canvas-formula": 3}, "b": {"type": "string", "x-canvas-formula": "  "}, "c": {"type": "string", "x-canvas-formula": ""}}}"#)
        expectEqual(read.fields.map { $0.formula }, [nil, nil, nil])
        let loop = try level(##"{"properties": {"a": {"$ref": "#/properties/a", "x-canvas-formula": "x"}}}"##)
        expectEqual(loop.fields.first?.formula, nil)
    },
    test("a field a formula fills is never needed: `required` names it and the composed schema doesn't") {
        let text = #"{"type": "object", "required": ["total", "name"], "properties": {"total": {"type": "number", "x-canvas-formula": "sum(items.cost)"}, "name": {"type": "string"}}}"#
        let read = try level(text)
        expectEqual(read.fields.map(\.isRequired), [false, true])
        let type = id(1)
        let resolved = Chain.resolve(types: [type], in: Shelf(nodes: [type: ChainNode(level: read)]))
        expectEqual(resolved.schema["required"], ["name"])
        expect(resolved.schema["properties"]?.objectValue?["total"]?.objectValue?["x-canvas-formula"] != nil, "the field is still checked as its kind")
        let after = try level(#"{"required": ["total"], "properties": {"total": {"type": "number"}}}"#)
        expectEqual(after.fields.map(\.isRequired), [true], "taking the formula away makes it needed again")
    },
    test("the first type to name a field supplies its whole definition, its formula too: inherited, restated without one, restated with its own") {
        let parent = id(1), child = id(2), grandchild = id(3), other = id(4)
        @MainActor func node(_ text: String, parents: [ShapeID] = []) throws -> ChainNode { ChainNode(level: try level(text), parents: parents) }
        let shelf = Shelf(nodes: [
            parent: try node(#"{"properties": {"total": {"type": "number", "x-canvas-formula": "sum(items.cost)"}, "name": {"type": "string"}}}"#),
            child: try node(#"{"properties": {"name": {"type": "string", "x-canvas-formula": "upper(x)"}}}"#, parents: [parent]),
            grandchild: try node(#"{"properties": {"total": {"type": "number", "minimum": 0}}}"#, parents: [child]),
            other: try node(#"{"properties": {"total": {"type": "number", "x-canvas-formula": "1"}}}"#, parents: [child]),
        ])
        func formulas(_ type: ShapeID) -> [String: String?] {
            Dictionary(uniqueKeysWithValues: Chain.resolve(types: [type], in: shelf).fields.map { ($0.field.name, $0.field.formula?.text) })
        }
        expectEqual(formulas(child), ["total": "sum(items.cost)", "name": "upper(x)"], "the child takes the parent's total and its own name's")
        expectEqual(formulas(grandchild), ["total": nil, "name": "upper(x)"], "restating it without one drops it")
        expectEqual(formulas(other), ["total": "1", "name": "upper(x)"], "restating it with its own takes that")
        let resolved = Chain.resolve(types: [grandchild], in: shelf)
        expectEqual(resolved.field(named: "total")?.source, grandchild)
    },
    test("a field's kind, as a formula says what it must come to") {
        let read = try level("""
        {"properties": {"a": {"type": "string"}, "b": {"type": "integer"}, "c": {"type": "string", "format": "date"},
          "d": {"type": "string", "format": "date-time"}, "e": {"type": "boolean"}, "f": {"enum": ["East", "2026-01-02", 3]},
          "g": {"type": "array", "items": {"type": "string"}}, "h": {"type": "object", "properties": {"x": {"type": "string"}}}}}
        """)
        let kinds = read.fields.map { FormulaKinds.kind(of: $0) }
        expectEqual(kinds, [.text, .number, .day, .day, .yesNo, .choice([.text("East"), .text("2026-01-02"), .number(3)]), nil, nil])
        expectEqual(read.fields.map { FormulaKinds.takes($0) }, [true, true, true, true, true, true, false, false])
    },
    test("the field book gives the formula a note's type has, and a type that moves it moves the book") {
        let editor = try formulaEditor()
        let type = editor.addType(#"{"properties": {"total": {"type": "number", "x-canvas-formula": "1 + 1"}}}"#, title: "Order")
        let book = try require(editor.fieldBook)
        expectEqual(book.fields(types: [type]).fields.map { $0.field.formula?.text }, ["1 + 1"])
        let before = book.revision
        editor.transact { $0.update(type) { $0[TypeSchemaProperty.self] = SchemaText(#"{"properties": {"total": {"type": "number", "x-canvas-formula": "2 + 2"}}}"#) } }
        expect(book.revision != before)
        expectEqual(book.fields(types: [type]).fields.map { $0.field.formula?.text }, ["2 + 2"])
    },
])

@MainActor let formulaEditTests = Suite("Formula edits", [
    test("a formula is set after the field's other members, in a compact text and in a spread-out one, the rest as typed") {
        let compact = #"{"type":"object","properties":{"cost":{"type":"number"},"name":{"type":"string"}}}"#
        expectEqual(TypeFormulaBook.text(compact, setting: kept("sum(items.cost)"), ofField: "cost"),
                    #"{"type":"object","properties":{"cost":{"type":"number","x-canvas-formula":"sum(items.cost)"},"name":{"type":"string"}}}"#)
        let spread = """
        {
          "type": "object",
          "properties": {
            "cost": {
              "type": "number",
              "title": "Cost"
            }
          }
        }
        """
        expectEqual(TypeFormulaBook.text(spread, setting: kept("sum(items.cost)"), ofField: "cost"), """
        {
          "type": "object",
          "properties": {
            "cost": {
              "type": "number",
              "title": "Cost",
              "x-canvas-formula": "sum(items.cost)"
            }
          }
        }
        """)
        let spaced = #"{ "properties": { "cost": { "type": "number" } } }"#
        expectEqual(TypeFormulaBook.text(spaced, setting: kept("1"), ofField: "cost"),
                    #"{ "properties": { "cost": { "type": "number", "x-canvas-formula": "1" } } }"#)
        expectEqual(TypeFormulaBook.text(#"{"properties": {"cost": {}}}"#, setting: kept("1"), ofField: "cost"),
                    #"{"properties": {"cost": {"x-canvas-formula": "1"}}}"#, "an empty field")
    },
    test("changing a formula replaces its text where it stands, and removing it takes the member and its comma away: the text comes back exactly") {
        let plain = """
        {
          "type": "object",
          "properties": {
            "cost":   {"type": "number"},
            "name":{"type":   "string"}
          }
        }
        """
        let set = try require(TypeFormulaBook.text(plain, setting: kept("a + b"), ofField: "cost"))
        expect(set.contains(#""x-canvas-formula": "a + b""#))
        let changed = try require(TypeFormulaBook.text(set, setting: kept("a * b"), ofField: "cost"))
        expectEqual(changed, set.replacingOccurrences(of: "a + b", with: "a * b"))
        expectEqual(TypeFormulaBook.text(changed, setting: KeptFormula(), ofField: "cost"), plain)
        expectEqual(TypeFormulaBook.text(plain, setting: KeptFormula(), ofField: "cost"), plain, "nothing to take away")
        // In the middle of a field's members, and as its only one.
        let middle = #"{"properties": {"a": {"type": "number", "x-canvas-formula": "1", "title": "A"}}}"#
        expectEqual(TypeFormulaBook.text(middle, setting: KeptFormula(), ofField: "a"), #"{"properties": {"a": {"type": "number", "title": "A"}}}"#)
        let only = #"{"properties": {"a": {"x-canvas-formula": "1"}}}"#
        expectEqual(TypeFormulaBook.text(only, setting: KeptFormula(), ofField: "a"), #"{"properties": {"a": {}}}"#)
        expectEqual(TypeFormulaBook.text(only, setting: kept("1\n\"2\""), ofField: "a"), #"{"properties": {"a": {"x-canvas-formula": "1\n\"2\""}}}"#)
    },
    test("a formula's names go to the type's $formulas, first in its properties, by field in the order set, sorted by name; with none the entry goes, and the directive with the last") {
        let text = #"{"type": "object", "properties": {"a": {"type": "number"}, "b": {"type": "number"}}}"#
        let a = id(1), b = id(2)
        let first = try require(TypeFormulaBook.text(text, setting: kept("x.y + z.w", ["z": 2, "x": 1]), ofField: "a"))
        expectEqual(first, """
        {"type": "object", "properties": {"$formulas": {"const": {"a": {"names": {"x": "\(a.rawValue.uuidString)", "z": "\(b.rawValue.uuidString)"}}}}, "a": {"type": "number", "x-canvas-formula": "x.y + z.w"}, "b": {"type": "number"}}}
        """)
        expectEqual(TypeFormulaBook.names(inSchema: first), ["a": ["x": a, "z": b]])
        let second = try require(TypeFormulaBook.text(first, setting: kept("q", ["q": 2]), ofField: "b"))
        expectEqual(TypeFormulaBook.names(inSchema: second), ["a": ["x": a, "z": b], "b": ["q": b]])
        let changed = try require(TypeFormulaBook.text(second, setting: kept("q + 1", ["q": 1]), ofField: "b"))
        expectEqual(TypeFormulaBook.names(inSchema: changed), ["a": ["x": a, "z": b], "b": ["q": a]])
        let none = try require(TypeFormulaBook.text(changed, setting: kept("1"), ofField: "b"))
        expectEqual(TypeFormulaBook.names(inSchema: none), ["a": ["x": a, "z": b]], "a formula that names nothing holds no entry")
        let cleared = try require(TypeFormulaBook.text(TypeFormulaBook.text(none, setting: KeptFormula(), ofField: "a") ?? "", setting: KeptFormula(), ofField: "b"))
        expectEqual(cleared, text, "taking every formula away brings the text back as it was")
    },
    test("the draft is written beside the formula, independent of it, with no names of its own") {
        let text = #"{"properties": {"a": {"type": "string"}}}"#
        let draftOnly = try require(TypeFormulaBook.text(text, setting: KeptFormula(draft: "avg(orders."), ofField: "a"))
        expectEqual(draftOnly, #"{"properties": {"a": {"type": "string", "x-canvas-draft": "avg(orders."}}}"#)
        let both = try require(TypeFormulaBook.text(draftOnly, setting: kept("avg(orders.total)", ["orders": 3], draft: "avg(orders.t"), ofField: "a"))
        let read = try field("a", in: both)
        expectEqual(read.formula, FormulaText("avg(orders.total)", names: ["orders": id(3)]))
        expectEqual(read.draft, "avg(orders.t")
        let formulaOnly = try require(TypeFormulaBook.text(both, setting: kept("avg(orders.total)", ["orders": 3]), ofField: "a"))
        expect(!formulaOnly.contains("x-canvas-draft"))
        expectEqual(try field("a", in: formulaOnly).formula?.names, ["orders": id(3)])
        expectEqual(TypeFormulaBook.text(formulaOnly, setting: KeptFormula(), ofField: "a")?.contains("formula"), false)
    },
    test("a formula or a draft of nothing but spaces says none: it is taken away with the names, and no names are kept for it") {
        let text = #"{"properties": {"a": {"type": "string"}}}"#
        for blank in ["", "  ", "\n\t"] {
            expectEqual(TypeFormulaBook.text(text, setting: kept(blank, ["orders": 3], draft: blank), ofField: "a"), text)
            let set = try require(TypeFormulaBook.text(text, setting: kept("avg(orders.total)", ["orders": 3], draft: "avg("), ofField: "a"))
            expectEqual(TypeFormulaBook.text(set, setting: kept(blank, ["orders": 3], draft: blank), ofField: "a"), text)
        }
    },
    test("a schema written whole keeps the names of the fields that still say a formula, and no others, unless it says them") {
        let held = HeldDirectives(adding: [TypeFormulaBook.directive])
        let two = #"{"properties": {"a": {"type": "number"}, "b": {"type": "number"}}}"#
        let before = try require(TypeFormulaBook.text(TypeFormulaBook.text(two, setting: kept("x", ["x": 1]), ofField: "a") ?? "", setting: kept("y", ["y": 2]), ofField: "b"))
        func names(_ written: String) -> [String: [String: ShapeID]] { TypeFormulaBook.names(inSchema: held.carried(from: before, into: written)) }
        expectEqual(names(#"{"properties": {"a": {"type": "number", "x-canvas-formula": "x + 1"}, "b": {"type": "number", "x-canvas-formula": "y"}}}"#), ["a": ["x": id(1)], "b": ["y": id(2)]])
        expectEqual(names(#"{"properties": {"a": {"type": "number", "x-canvas-formula": "x"}, "b": {"type": "number"}}}"#), ["a": ["x": id(1)]], "b says no formula now")
        expectEqual(names(#"{"properties": {"a": {"type": "number", "x-canvas-formula": "x"}}}"#), ["a": ["x": id(1)]], "b is gone")
        expectEqual(held.carried(from: before, into: two), two, "no formula, no names")
        // What it says itself stands, whatever its fields say.
        let says = #"{"properties": {"$formulas": {"const": {"b": {"names": {"z": "\#(id(3).rawValue.uuidString)"}}}}, "b": {"type": "number"}}}"#
        expectEqual(held.carried(from: before, into: says), says)
        // Written again over itself it changes nothing, so a script run twice says the same.
        let once = held.carried(from: before, into: #"{"properties": {"a": {"type": "number", "x-canvas-formula": "x"}}}"#)
        expectEqual(held.carried(from: once, into: #"{"properties": {"a": {"type": "number", "x-canvas-formula": "x"}}}"#), once)
    },
    test("a draft is held aside as the names are: a schema written whole keeps it on a field that still takes a formula, and a change to it alone says the same") {
        let held = HeldDirectives(adding: [TypeFormulaBook.directive])
        let plain = #"{"properties": {"a": {"type": "number", "x-canvas-formula": "1"}, "b": {"type": "string"}}}"#
        let drafted = try require(TypeFormulaBook.text(plain, setting: kept("1", draft: "1 +"), ofField: "a"))
        expectEqual(held.stripped(drafted), plain, "never sent to the model")
        expect(held.sameButHeld(plain, drafted) && held.sameButHeld(drafted, drafted.replacingOccurrences(of: "1 +", with: "1 + 2")))
        expect(!held.sameButHeld(plain, drafted.replacingOccurrences(of: #""1""#, with: #""2""#)), "the formula is the field's")
        expectEqual(held.carried(from: drafted, into: plain), drafted)
        let list = #"{"properties": {"a": {"type": "array", "items": {"type": "string"}}}}"#
        expectEqual(held.carried(from: drafted, into: list), list, "a list takes none")
        let own = #"{"properties": {"a": {"type": "number", "x-canvas-draft": "2"}}}"#
        expectEqual(held.carried(from: drafted, into: own), own, "it says its own")
        // Without formulas in the list of plugins the keyword is as any other.
        expectEqual(HeldDirectives().stripped(drafted), drafted)
    },
    test("nothing is written for text that isn't a JSON object, a field the schema doesn't have, or a name that is a directive's") {
        expectEqual(TypeFormulaBook.text("{\"properties\": ", setting: kept("1"), ofField: "a"), nil)
        expectEqual(TypeFormulaBook.text("[1]", setting: kept("1"), ofField: "a"), nil)
        expectEqual(TypeFormulaBook.text(#"{"properties": {"a": {}}}"#, setting: kept("1"), ofField: "b"), nil)
        expectEqual(TypeFormulaBook.text(#"{"properties": {"a": 3}}"#, setting: kept("1"), ofField: "a"), nil)
        expectEqual(TypeFormulaBook.text(#"{"properties": {"$title": {}}}"#, setting: kept("1"), ofField: "$title"), nil)
        expectEqual(TypeFormulaBook.text(#"{"type": "object"}"#, setting: kept("1"), ofField: "a"), nil)
    },
    test("a copy of a type names the copies of what it was copied with: $formulas' ids are mapped on a paste, as its $refs are") {
        let a = id(1), b = id(2), copy = id(3)
        let text = try require(TypeFormulaBook.text(#"{"properties": {"a": {"type": "number"}, "b": {"type": "number"}}}"#,
                                                      setting: kept("x + y", ["x": 1, "y": 2]), ofField: "a"))
        var named: [ShapeID] = []
        SchemaText(text).forEachNamedShape { named.append($0) }
        expectEqual(named, [a, b])
        let mapped = SchemaText(text).renamingShapes { $0 == a ? copy : nil }
        expectEqual(TypeFormulaBook.names(inSchema: mapped.text), ["a": ["x": copy, "y": b]])
        expectEqual(mapped.text, text.replacingOccurrences(of: a.rawValue.uuidString, with: copy.rawValue.uuidString), "the rest as it was")
        expectEqual(SchemaText(text).renamingShapes { _ in nil }, SchemaText(text))
    },
])

@MainActor let formulaWriterTests = Suite("Formula writer", [
    test("Change Formula is one step that sets, changes and removes a formula and its draft with its names, and undo and redo put the text back exactly") {
        let editor = try formulaEditor()
        let type = editor.addType(#"{"type": "object", "properties": {"total": {"type": "number"}}}"#, title: "Order")
        let writer = try require(editor.fieldDefiner)
        var texts = [schema(editor, type)]
        @MainActor func step(_ formula: KeptFormula) throws {
            expect(writer.setFormula(formula, ofField: "total", in: type))
            expectEqual(editor.undoHistory.undoName, "Change Formula")
            texts.append(schema(editor, type))
            expect(texts.last != texts[texts.count - 2])
        }
        try step(kept("sum(items.cost)", ["items": 5]))
        expectEqual(writer.formula(ofField: "total", in: type), kept("sum(items.cost)", ["items": 5]))
        try step(kept("sum(items.cost)", ["items": 6], draft: "sum(items."))
        try step(KeptFormula(draft: "sum("))
        try step(KeptFormula())
        expectEqual(texts.last, texts.first)
        for earlier in texts.dropLast().reversed() {
            editor.undo()
            expectEqual(schema(editor, type), earlier)
        }
        for later in texts.dropFirst() {
            editor.redo()
            expectEqual(schema(editor, type), later)
        }
        expectEqual(editor.fieldBook?.fields(types: [type]).fields.first?.field.formula, nil)
    },
    test("it changes nothing and makes no step for the same formula, a field that isn't there, a kind that takes none (which may still be given none), a shape that is no type and a schema that isn't JSON") {
        let editor = try formulaEditor()
        let type = editor.addType(#"{"properties": {"total": {"type": "number", "x-canvas-formula": "1"}, "tags": {"type": "array", "items": {"type": "string"}, "x-canvas-formula": "a"}}}"#)
        let writer = try require(editor.fieldDefiner)
        let note = editor.addInstance("plain", of: [])
        let start = editor.revision, undoable = editor.undoHistory.undoName, text = schema(editor, type)
        @MainActor func nothing(_ what: String, _ body: () -> Bool) {
            expect(!body(), what)
            expectEqual(editor.revision, start, what)
            expectEqual(editor.undoHistory.undoName, undoable, what)
            expectEqual(schema(editor, type), text, what)
        }
        nothing("the same") { writer.setFormula(kept("1"), ofField: "total", in: type) }
        nothing("no field") { writer.setFormula(kept("1"), ofField: "nope", in: type) }
        nothing("a list") { writer.setFormula(kept("1"), ofField: "tags", in: type) }
        nothing("a draft on a list") { writer.setFormula(KeptFormula(draft: "1"), ofField: "tags", in: type) }
        nothing("another shape") { writer.setFormula(kept("1"), ofField: "total", in: ShapeID()) }
        nothing("a note") { writer.setFormula(kept("1"), ofField: "total", in: note) }
        expect(writer.setFormula(KeptFormula(), ofField: "tags", in: type), "a formula that does nothing may still be taken away")
        expect(!schema(editor, type).contains(#""a""#))
        let broken = editor.addType(#"{"properties": {"a": "#)
        let before = editor.revision
        expect(!writer.setFormula(kept("1"), ofField: "a", in: broken))
        expectEqual(editor.revision, before)
    },
    test("a type that can't change is refused and heard, before any transaction: no step") {
        let log = RefusalLog()
        let editor = try formulaEditor(more: [FreezingPlugin(log: log)])
        let type = editor.addType(#"{"properties": {"total": {"type": "number"}}}"#)
        let writer = try require(editor.fieldDefiner)
        editor.freeze([type])
        let start = editor.revision, undoable = editor.undoHistory.undoName, text = schema(editor, type)
        expect(!writer.setFormula(kept("1"), ofField: "total", in: type))
        expectEqual(log.refusals, [[type]])
        expectEqual(schema(editor, type), text)
        expectEqual(editor.revision, start)
        expectEqual(editor.undoHistory.undoName, undoable)
        editor.freeze([type], false)
        expect(writer.setFormula(kept("1"), ofField: "total", in: type))
    },
    test("a field that becomes another kind keeps its formula and its draft, and its names stay; a field taken out takes its names; a field renamed keeps all") {
        let editor = try formulaEditor()
        let type = editor.addType(#"{"type": "object", "properties": {"total": {"type": "number", "title": "Total"}, "other": {"type": "string"}}}"#)
        let writer = try require(editor.fieldDefiner)
        expect(writer.setFormula(kept("sum(items.cost)", ["items": 5], draft: "sum(i"), ofField: "total", in: type))
        expect(writer.setFormula(kept("x", ["x": 8]), ofField: "other", in: type))
        let formula = writer.formula(ofField: "total", in: type)
        for kind in [DefinedKind.text, .choice, .yesNo, .date, .number] {
            expect(writer.changeKind(of: "total", to: kind, in: type), "\(kind)")
            expectEqual(writer.formula(ofField: "total", in: type), formula, "\(kind)")
        }
        expect(writer.renameField("total", to: "Grand total", in: type))
        expectEqual(writer.formula(ofField: "total", in: type), formula)
        expectEqual(TypeFormulaBook.names(inSchema: schema(editor, type)), ["total": ["items": id(5)], "other": ["x": id(8)]])
        expect(writer.removeField("total", from: type))
        expectEqual(TypeFormulaBook.names(inSchema: schema(editor, type)), ["other": ["x": id(8)]])
        expect(writer.removeField("other", from: type))
        expect(!schema(editor, type).contains("formulas"), "the directive goes with its last entry")
        editor.undo()
        editor.undo()
        expectEqual(writer.formula(ofField: "total", in: type), formula, "undo brings it back")
    },
    test("a type given a formula by the writer is read by a note of it: the book's field says it, and the note's field is never needed or filled") {
        let editor = try formulaEditor()
        let type = editor.addType(#"{"type": "object", "required": ["total"], "properties": {"total": {"type": "number"}, "name": {"type": "string"}}}"#, title: "Order")
        let note = editor.addInstance("", of: [type])
        expect(editor.issues(note).contains { $0.severity == .incomplete }, "needed, until it has a formula")
        let writer = try require(editor.fieldDefiner)
        expect(writer.setFormula(kept("sum(items.cost)"), ofField: "total", in: type))
        let resolved = try require(editor.fieldBook).fields(of: try require(editor.document[note]))
        expectEqual(resolved.fields.map { $0.field.formula?.text }, ["sum(items.cost)", nil])
        expect(editor.issues(note).allSatisfy { $0.severity != .incomplete }, "\(editor.issues(note).map(\.message))")
        // Typed under it, a value is still checked as any typed value is: it stands over the formula.
        editor.transact { $0.update(note) { $0[FieldValuesProperty.self] = FieldValues(["total": "much"]) } }
        expect(editor.issues(note).contains { $0.severity == .error }, "\(editor.issues(note).map(\.message))")
        editor.transact { $0.update(note) { $0[FieldValuesProperty.self] = FieldValues(["total": 4]) } }
        expect(editor.issues(note).allSatisfy { $0.severity != .error })
    },
])

// MARK: The type's JSON says what is wrong with a formula

@MainActor private func warnings(_ editor: CanvasEditor, _ type: ShapeID) -> [String] {
    editor.issues(type).filter { $0.severity == .warning }.map(\.message)
}

/// What a type offers at the caret marked `|`.
@MainActor private func offered(_ marked: String) -> [String] {
    let parts = marked.split(separator: "|", omittingEmptySubsequences: false)
    return TypeCompletions.completions(in: parts.joined(), at: parts[0].utf16.count)?.items.map(\.label) ?? []
}

@MainActor let formulaIssueTests = Suite("Formula trouble in a type's JSON", [
    test("a formula that isn't text is a warning the meta-schema says; so is a draft that isn't") {
        let editor = try formulaEditor()
        let type = editor.addType(#"{"properties": {"a": {"type": "number", "x-canvas-formula": 3}, "b": {"type": "string", "x-canvas-draft": true}, "c": {"type": "string", "x-canvas-formula": "1"}}}"#)
        expectEqual(editor.issues(type).count, 2, "\(warnings(editor, type))")
        expectEqual(warnings(editor, type), ["Properties › a › x-canvas-formula should be a string, not 3.",
                                             "Properties › b › x-canvas-draft should be a string, not true."])
        expect(editor.issues(type).allSatisfy { $0.severity == .warning && $0.field == "schema" }, "\(warnings(editor, type))")
    },
    test("a formula on a field of a kind that takes none is a warning on the type that wrote it, by the field's name; one on a kind that takes it is none") {
        let editor = try formulaEditor()
        let type = editor.addType("""
        {"properties": {"tags": {"type": "array", "items": {"type": "string"}, "x-canvas-formula": "a"},
                        "shipping address": {"type": "object", "properties": {"city": {"type": "string"}}, "x-canvas-draft": "b"},
                        "total": {"type": "number", "x-canvas-formula": "1"}}}
        """, title: "Order")
        expectEqual(warnings(editor, type), ["“tags” has a formula, and a field of its kind takes none.",
                                             "“shipping address” has a formula, and a field of its kind takes none."])
        // A type built on it is not the one that wrote them.
        let child = editor.addType(#"{"properties": {"own": {"type": "string"}}}"#, title: "Rush order")
        editor.addTypeLink(type, to: child)
        expectEqual(warnings(editor, child), [])
        // Taking the formula away, or making the field a kind that takes one, clears it.
        expect(try require(editor.fieldDefiner).setFormula(KeptFormula(), ofField: "tags", in: type))
        expect(try require(editor.fieldDefiner).changeKind(of: "shipping address", to: .text, in: type))
        expectEqual(warnings(editor, type), [], "the other said a draft, which a text field takes")
    },
    test("a type that writes a field again without the formula a type it builds on gives it says so; with its own, or with none to lose, it says nothing") {
        let editor = try formulaEditor()
        let customer = editor.addType(#"{"properties": {"average order": {"type": "number", "x-canvas-formula": "avg(orders.total)"}, "name": {"type": "string"}}}"#, title: "Customer")
        let vip = editor.addType(#"{"properties": {"average order": {"type": "number", "minimum": 0}, "name": {"type": "string"}}}"#, title: "VIP")
        let own = editor.addType(#"{"properties": {"average order": {"type": "number", "x-canvas-formula": "1"}}}"#, title: "Own")
        let plain = editor.addType(#"{"properties": {"since": {"type": "string"}}}"#, title: "Plain")
        editor.addTypeLink(customer, to: [vip, own, plain])
        expectEqual(warnings(editor, vip), ["average order is worked out by Customer; this type’s own definition has none."])
        expectEqual(warnings(editor, own), [])
        expectEqual(warnings(editor, plain), [])
        expectEqual(warnings(editor, customer), [])
        // The grandchild that restates it too has nothing to lose to its nearest type, which dropped it already.
        let rush = editor.addType(#"{"properties": {"average order": {"type": "number"}}}"#, title: "Rush")
        editor.addTypeLink(vip, to: rush)
        expectEqual(warnings(editor, rush), [], "without its own definition it would have VIP's, which has none")
        // Writing it again with the formula, through the writer, clears it; undo says it again.
        expect(try require(editor.fieldDefiner).setFormula(kept("avg(orders.total)"), ofField: "average order", in: vip))
        expectEqual(warnings(editor, vip), [])
        expectEqual(warnings(editor, rush), ["average order is worked out by VIP; this type’s own definition has none."], "the nearest type that works it out")
        editor.undo()
        expectEqual(warnings(editor, vip).count, 1)
    },
    test("completion offers the formula's keyword in a field that holds one value, in no other, and never the draft") {
        for kind in [#""type": "string""#, #""type": "number""#, #""type": "integer""#, #""type": "boolean""#, #""enum": ["a", "b"]"#, #""type": "string", "format": "date""#] {
            let labels = offered(#"{"properties": {"a": {\#(kind), |}}}"#)
            expect(labels.contains(TypeFormulaBook.keyword), kind)
            expect(!labels.contains(TypeFormulaBook.draftKeyword), kind)
        }
        for kind in [#""type": "array""#, #""type": "object""#] {
            expect(!offered(#"{"properties": {"a": {\#(kind), |}}}"#).contains(TypeFormulaBook.keyword), kind)
        }
        let typed = offered(#"{"properties": {"a": {"type": "object", "x-ca|"}}}"#)
        expect(typed.contains(TypeFormulaBook.keyword), "typed, whatever the kind says")
        expect(!typed.contains(TypeFormulaBook.draftKeyword))
        // A field's schema may be one of the schema's own parts; a member of a group, an element of a list and the schema itself take none.
        expect(offered(##"{"properties": {"a": {"$ref": "#/$defs/m"}}, "$defs": {"m": {"type": "number", |}}}"##).contains(TypeFormulaBook.keyword))
        for nested in [#"{"properties": {"a": {"type": "object", "properties": {"b": {"type": "number", |}}}}}"#, #"{"properties": {"a": {"type": "array", "items": {"type": "number", |}}}}"#,
                       #"{"type": "object", "x-ca|"}"#] {
            expect(!offered(nested).contains(TypeFormulaBook.keyword), nested)
        }
        expect(!offered(#"{"properties": {"a": {"type": "number", "x-canvas-formula": "x", |}}}"#).contains(TypeFormulaBook.keyword), "not twice")
    },
])

// MARK: What the model and a query are never asked of a field a formula fills

@MainActor let formulaFieldTests = Suite("Formula fields are not filled", [
    test("the model is told the fields a formula doesn't fill, and what it says of one is never written") {
        let b = try FillBench(more: [FormulasPlugin(), TypeFormulasPlugin()])
        let type = b.editor.addType("""
        {"type": "object", "properties": {"purpose": {"type": "string"}, "estimate": {"type": "integer", "x-canvas-formula": "1 + 1"},
                                           "late": {"type": "boolean", "x-canvas-formula": "true"}}}
        """, title: "Feature")
        let note = b.editor.addInstance(of: [type])
        b.typeWords(note, "sort the mail, three points")
        b.fillNow(note, answer: #"{"purpose": "sort the mail", "estimate": 3, "late": true}"#)
        expect(b.message.contains("\"purpose\""), b.message)
        expect(!b.message.contains("estimate") && !b.message.contains("late"), b.message)
        expectEqual(b.values(note), FieldValues(["purpose": "sort the mail"]))
    },
    test("a field given a formula while the model reads the words is left to the formula; the answer's other fields are written") {
        let b = try FillBench(more: [FormulasPlugin(), TypeFormulasPlugin()])
        let type = b.editor.addType(#"{"type": "object", "properties": {"purpose": {"type": "string"}, "estimate": {"type": "integer"}}}"#, title: "Feature")
        let note = b.editor.addInstance(of: [type])
        b.typeWords(note, "sort the mail, three points")
        b.model.holdsAnswers = true
        b.model.queue(#"{"purpose": "sort the mail", "estimate": 3}"#)
        b.endEditing(note)
        spinRunLoop(until: { b.model.waiting == 1 })
        expect(b.message.contains("estimate"), b.message)
        expect(try require(b.editor.fieldDefiner).setFormula(kept("1 + 1"), ofField: "estimate", in: type))
        b.model.release()
        spinRunLoop(until: { b.fill.status(of: note) != .filling })
        expectEqual(b.values(note), FieldValues(["purpose": "sort the mail"]))
    },
    test("the model is sent no draft and no formula: not of a field with a draft alone, nor of one whose kind takes none") {
        let b = try FillBench(more: [FormulasPlugin(), TypeFormulasPlugin()])
        let type = b.editor.addType("""
        {"type": "object", "properties": {"purpose": {"type": "string", "x-canvas-draft": "upper("},
                                           "tags": {"type": "array", "items": {"type": "string", "x-canvas-formula": "b"}, "x-canvas-formula": "a"}}}
        """, title: "Feature")
        let note = b.editor.addInstance(of: [type])
        b.typeWords(note, "sort the mail")
        b.fillNow(note, answer: #"{"purpose": "sort the mail"}"#)
        expect(b.message.contains("purpose") && b.message.contains("tags"), b.message)
        expect(!b.message.contains("x-canvas"), b.message)
        expectEqual(b.values(note), FieldValues(["purpose": "sort the mail"]))
    },
    test("a note whose every field a formula fills is not read at all") {
        let b = try FillBench(more: [FormulasPlugin(), TypeFormulasPlugin()])
        let type = b.editor.addType(#"{"type": "object", "properties": {"estimate": {"type": "integer", "x-canvas-formula": "1 + 1"}}}"#, title: "Feature")
        let note = b.editor.addInstance(of: [type])
        b.typeWords(note, "three points")
        b.endEditing(note)
        b.settle()
        expectEqual(b.model.requests.count, 0)
    },
    test("a query that says a value for the field makes none: a placed shape is not made to hold what a formula works out") {
        let editor = try bondEditor(more: [QueriesPlugin(), TypeQueriesPlugin(), FormulasPlugin(), TypeFormulasPlugin()])
        let type = editor.addType(#"{"properties": {"cost": {"type": "number", "x-canvas-formula": "1"}, "size": {"type": "number"}}}"#, title: "Order")
        let queries = try require(editor.queries)
        var record = instanceRecord(of: [type])
        record[IsAProperty.self] = [TypeLink(type)]
        expectEqual(queries.fit(record, toMatch: "[fieldValues.size=4]")?[FieldValuesProperty.self], FieldValues(["size": 4]))
        expectEqual(queries.fit(record, toMatch: "[fieldValues.cost=4]")?[FieldValuesProperty.self], nil)
        expectEqual(queries.fit(record, toMatch: "[fieldValues.cost=4][fieldValues.size=2]")?[FieldValuesProperty.self], FieldValues(["size": 2]))
    },
])

// MARK: The model that keeps a type's words and its schema in step

@MainActor let formulaSyncTests = Suite("A type's formulas and the model", [
    test("a draft and the names of a formula ask the model nothing and stay in step; it is sent the formula and neither of them, and the schema it writes keeps both") {
        let b = try SyncBench(more: [FormulasPlugin(), TypeFormulasPlugin()])
        let id = b.place()
        b.typeWords(id, "a pet in my household")
        b.sync(id, answer: petSchema)
        let writer = try require(b.editor.fieldDefiner)
        expect(writer.setFormula(kept("year(today) - age"), ofField: "birthYear", in: id))
        b.sync(id, answer: "<answer>a pet in my household, its birth year worked out</answer>")
        let asked = b.model.requests.count
        expectEqual(asked, 2, "a formula is something the words may say")
        // The names, then a draft, then the draft with the JSON laid out anew.
        expect(writer.setFormula(kept("year(today) - age", ["age": 5]), ofField: "birthYear", in: id))
        expect(writer.setFormula(kept("year(today) - age", ["age": 5], draft: "year("), ofField: "birthYear", in: id))
        expect(b.sync.isInStep(id))
        b.typeSchema(id, (b.schema(id) ?? "").replacingOccurrences(of: "year(\"", with: "year(to\"") + "\n")
        b.sync.commit(id)
        b.scheduler.advance(by: .seconds(10))
        b.settle()
        expectEqual(b.model.requests.count, asked, "nothing asked")
        expectEqual(writer.formula(ofField: "birthYear", in: id), kept("year(today) - age", ["age": 5], draft: "year(to"))
        b.typeWords(id, "a pet in my household, its birth year worked out, and its vet")
        let answer = """
        {"type": "object", "properties": {"name": {"type": "string"}, "birthYear": {"type": "integer", "x-canvas-formula": "year(today) - age"}, "vet": {"type": "string"}}}
        """
        b.sync(id, answer: answer)
        let sent = try require(b.message(asked))
        expect(sent.contains("\"x-canvas-formula\": \"year(today) - age\""), sent)
        expect(!sent.contains("$formulas") && !sent.contains("x-canvas-draft"), sent)
        expectEqual(writer.formula(ofField: "birthYear", in: id), kept("year(today) - age", ["age": 5], draft: "year(to"))
        // A schema it writes without the formula leaves no names behind for the next formula of the field.
        b.typeWords(id, "a pet in my household, its birth year, and its vet")
        b.sync(id, answer: answer.replacingOccurrences(of: #", "x-canvas-formula": "year(today) - age""#, with: ""))
        expectEqual(TypeFormulaBook.names(inSchema: b.schema(id) ?? ""), [:])
        expectEqual(writer.formula(ofField: "birthYear", in: id).formula, nil)
    },
    test("a draft written alone is told to what reads the chain, and no other thing about the type moves but its fields") {
        let editor = try formulaEditor()
        let type = editor.addType(#"{"properties": {"total": {"type": "number"}}}"#)
        let book = try require(editor.fieldBook), writer = try require(editor.fieldDefiner)
        _ = book.fields(types: [type])
        expect(writer.setFormula(KeptFormula(draft: "1 +"), ofField: "total", in: type))
        expectEqual(book.fields(types: [type]).fields.first?.field.draft, "1 +")
        expect(writer.setFormula(KeptFormula(draft: "1 + 1"), ofField: "total", in: type))
        expectEqual(book.fields(types: [type]).fields.first?.field.draft, "1 + 1")
    },
])

// MARK: A type drawn by a script

@MainActor let formulaDrawTests = Suite("A type with formulas, drawn", [
    test("a type's schema written whole, as a script is run again, keeps the shapes its formulas name and a draft, and the second run changes nothing; a formula it leaves out takes its names") {
        let editor = try bondEditor(more: [DrawPlugin(), TitleNamesPlugin(), TypeNamesPlugin(), FieldValuesPlugin(), ValidationChecksPlugin(), FormulasPlugin(), TypeFormulasPlugin()])
        editor.viewportDidResize(to: CGSize(width: 800, height: 600))
        @MainActor func run(_ schema: String) throws {
            try drawScript("memo \"Order\" schema: \(String(decoding: JSONEncoder().encode(schema), as: UTF8.self).replacingOccurrences(of: "\\/", with: "/"))", on: editor)
        }
        let written = #"{"type": "object", "properties": {"total": {"type": "number", "x-canvas-formula": "sum(items.cost)"}, "due": {"type": "string"}}}"#
        try run(written)
        let type = try require(editor.document.shapes.first { $0[TypeSchemaProperty.self] != nil }).id
        expectEqual(schema(editor, type), written)
        let writer = try require(editor.fieldDefiner)
        let whole = kept("sum(items.cost)", ["items": 5], draft: "sum(items.")
        expect(writer.setFormula(whole, ofField: "total", in: type))
        expect(writer.setFormula(kept("today", ["today": 6]), ofField: "due", in: type))
        let count = editor.document.shapes.count
        try run(written)
        expectEqual(writer.formula(ofField: "total", in: type), whole, "as the script has it, with what it names and the draft")
        expectEqual(writer.formula(ofField: "due", in: type), KeptFormula(), "the script's type has none there")
        expectEqual(TypeFormulaBook.names(inSchema: schema(editor, type)), ["total": ["items": id(5)]])
        let settled = schema(editor, type), revision = editor.revision
        try run(written)
        expectEqual(schema(editor, type), settled)
        expectEqual(editor.revision, revision, "nothing committed")
        expectEqual(editor.document.shapes.count, count)
    },
])
