import Canvas
import CanvasTesting
import Formulas
import Foundation
import TestKit

// A formula read once: where its parts are, what they read, and what a text may be.

/// A tree with no ranges: what two readings of one formula are compared by.
func structure(_ node: FormulaNode) -> String {
    switch node.content {
    case .constant(let value): return "k(\(value))"
    case .name(let name): return "n(\(name))"
    case .query(let query): return "q(\(query))"
    case .not(let part): return "not(\(structure(part)))"
    case .minus(let part): return "minus(\(structure(part)))"
    case .binary(let op, let left, let right): return "\(op.rawValue)(\(structure(left)),\(structure(right)))"
    case .call(let call): return "\(call.name)(\(call.arguments.map(structure).joined(separator: ",")))"
    case .path(let root, let steps):
        let parts = steps.map { step -> String in
            switch step.kind {
            case .name(let name): "." + name
            case .each(let part): ".(" + structure(part) + ")"
            case .test(let part): "[" + structure(part) + "]"
            }
        }
        return "path(\(structure(root)),\(parts.joined()))"
    }
}

/// What is wrong with how a text is written, or nil.
func problem(reading text: String) -> FormulaProblem? {
    do {
        _ = try FormulaTree(reading: text)
        return nil
    } catch {
        return error
    }
}

@MainActor let treeTests = Suite("Reading", [
    test("every part knows the characters it was read from") {
        let tree = try FormulaTree(reading: "avg(orders.total)")
        expectEqual(tree.root.range, 0..<17)
        expectEqual(tree.references.map(\.range), [4..<16])
        expectEqual(tree.references.map(\.argumentOf), ["avg"])
        expectEqual(tree.names.map(\.name), ["orders", "total"])
        expectEqual(tree.names.map(\.range), [4..<10, 11..<16])
        expectEqual(tree.names.map(\.place), [.shape, .step])
        let led = try FormulaTree(reading: "  = (1 + 2) * x")
        expectEqual(led.root.range, 4..<15)
        expectEqual(String(Array(led.text)[led.root.range]), "(1 + 2) * x")
    },
    test("a name is written as its row spells it, spaces and all") {
        let tree = try FormulaTree(reading: "placed  by.average order + 1")
        expectEqual(tree.names.map(\.name), ["placed by", "average order"])
        expectEqual(structure(tree.root), "+(path(n(placed by),.average order),k(number(1.0)))")
    },
    test("queries in braces are read as written, quotes and all, and are found") {
        let tree = try FormulaTree(reading: "count({:is-a(\"Task\") }) + {\"a}b\"}.x")
        expectEqual(tree.queries.map(\.text), [":is-a(\"Task\")", "\"a}b\""])
    },
    test("a text that stops before it is whole is unfinished, and any other mistake is a slip") {
        for text in ["avg(", "1 +", "'abc", "{:is-a(", "orders.", "(1"] {
            expectEqual(problem(reading: text)?.kind, .unfinished, text)
        }
        for text in ["1 2", "a $ b", "1.2.3", ")", "a and", "not", ""] {
            let found = problem(reading: text)
            expect(found != nil && found?.range != nil, text)
        }
        expectEqual(problem(reading: "1 2")?.kind, .slip)
        expectEqual(problem(reading: "a $ b")?.message, "“$” has no meaning in a formula.")
        expectEqual(problem(reading: "1.2.3")?.message, "“1.2.3” isn’t a number.")
    },
    test("a formula nested too deep or too long is a slip with a message, never a crash") {
        let deep = String(repeating: "(", count: 4_000) + "1" + String(repeating: ")", count: 4_000)
        expectEqual(problem(reading: deep)?.message, "This is nested too deeply to read.")
        expectEqual(problem(reading: Array(repeating: "1", count: 400).joined(separator: " + "))?.message, "This is nested too deeply to read.")
        expectEqual(problem(reading: String(repeating: "not ", count: 5_000) + "yes")?.kind, .slip)
        expectEqual(problem(reading: String(repeating: "1 + ", count: 3_000) + "1")?.message, "A formula is at most 10000 characters.")
        expect(problem(reading: Array(repeating: "1", count: 60).joined(separator: " + ")) == nil)
    },
    test("a tree written out reads back as the same tree") {
        for text in ["AVG( Orders.Total )", "a - (b - c) * -d", "not (a = b) and c or d", "x[y > 1].(z + 1).w", "'it\\'s' & \"q\" & 2026-12-31", "me.'2027 plan' + me.'and'", "(a.b).c", "- -1", "{:scope > x}.n"] {
            let tree = try FormulaTree(reading: text)
            let again = try FormulaTree(reading: tree.canonical)
            expectEqual(structure(again.root), structure(tree.root), text)
            expectEqual(again.canonical, tree.canonical, text)
        }
    },
])

@MainActor let closedTests = Suite("Closed parts", [
    test("the largest parts that read something and nothing of the shape are closed") {
        let tree = try FormulaTree(reading: "sum({:is-a(\"Task\")}.points) * rate + count({:is-a(\"Task\")}[due < today])")
        expectEqual(tree.closedParts.map(\.text), ["sum({:is-a(\"Task\")}.points)", "count({:is-a(\"Task\")}[due < today])"])
        expectEqual(tree.closedParts.map(\.range), [0..<27, 37..<72])
    },
    test("a part that names the shape, me or :scope is not closed, and one that reads nothing is not either") {
        for text in ["sum(orders.total)", "count({:scope > b})", "1 + 2", "today", "me"] {
            expect(try FormulaTree(reading: text).closedParts.isEmpty, text)
        }
        // What is closed in it is the query alone.
        expectEqual(try FormulaTree(reading: "{:is-a(\"T\")}[x > me.y].z").closedParts.map(\.text), ["{:is-a(\"T\")}"])
        expectEqual(try FormulaTree(reading: "{\"a:scope\"}.x").closedParts.count, 1)
        expectEqual(try FormulaTree(reading: "{x:scope-less}.x").closedParts.count, 1)
    },
    test("what a sort goes by is the item's, not the shape's") {
        expectEqual(try FormulaTree(reading: "first(sort({:is-a('T')}, due))").closedParts.count, 1)
        expectEqual(try FormulaTree(reading: "first(sort({:is-a('T')}, me.due))").closedParts.count, 1)
        expectEqual(try FormulaTree(reading: "first(sort(items, due))").closedParts.count, 0)
    },
    test("a part has the same text whatever formula it stands in") {
        let a = try FormulaTree(reading: "sum( {:is-a(\"T\")}.p ) + rate").closedParts
        let b = try FormulaTree(reading: "rate * SUM({:is-a(\"T\")}.p)").closedParts
        expectEqual(a, b)
        expectEqual(a.map(\.text), ["sum({:is-a(\"T\")}.p)"])
    },
])
