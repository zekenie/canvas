import Canvas
import CanvasTesting
import Formulas
import Foundation
import TestKit

// Formulas made at random, from a seed: reading never crashes or hangs, writing a tree and reading it again gives the tree,
// working out twice gives the same, and a world that isn't ready at random reads comes to the same answer.

struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Formulas over the orders board: names, rows, queries, tests, steps, functions, operators and days, in any shape.
struct FormulaMaker {
    var random: SplitMix64

    private mutating func pick<T>(_ items: [T]) -> T { items[Int(random.next() % UInt64(items.count))] }
    private mutating func chance(_ percent: UInt64) -> Bool { random.next() % 100 < percent }
    private mutating func space() -> String { pick(["", " ", "  ", "\n"]) }

    private let names = ["total", "placed", "paid", "region", "name", "averageOrder", "average order", "orders", "placedBy", "placed by", "color", "inside", "incoming", "outgoing", "parent", "nothing", "me", "today", "Orders", "TOTAL"]
    private let queries = ["{:is-a(\"Order\")}", "{:is-a(\"Customer\")}", "{:edge-to(:scope)}", "{:start-of(arrow:is-a(\"Placed by\"):ends-at(:scope))}", "{\"Acme\"}", "{:nope}", "{ }"]
    private let functions = ["sum", "avg", "min", "max", "count", "any", "all", "first", "last", "sort", "unique", "join", "contains", "if", "round", "abs", "date", "year", "month", "day", "SUM", "nope"]
    private let operators = ["+", "-", "*", "/", "&", "=", "!=", "<", "<=", ">", ">=", "and", "or", "==", "<>", "≤", "×"]

    mutating func formula(_ depth: Int = 0) -> String {
        let limit = depth > 4 ? 3 : 12
        switch Int(random.next() % UInt64(limit)) {
        case 0: return String(Int(random.next() % 200))
        case 1: return pick(["0.5", "1.", ".25", "50%", "1e3", "2026-12-09", "2026-13-40", "'West'", "\"soon\"", "“West”", "yes", "no", "blank", "''", "'a\\'b'"])
        case 2: return pick(names)
        case 3: return pick(queries)
        case 4: return path(depth)
        case 5: return pick(functions) + "(" + (0..<Int(random.next() % 4)).map { _ in formula(depth + 1) }.joined(separator: pick([",", ", "])) + ")"
        case 6, 7: return formula(depth + 1) + space() + pick(operators) + space() + formula(depth + 1)
        case 8: return pick(["not ", "-", "- -"]) + formula(depth + 1)
        case 9: return "(" + formula(depth + 1) + ")"
        case 10: return pick(["if(", "sum(", "count("]) + path(depth + 1) + ")"
        default: return path(depth)
        }
    }

    private mutating func path(_ depth: Int) -> String {
        var text = chance(30) ? pick(queries) : pick(names)
        for _ in 0..<Int(random.next() % 4) {
            switch Int(random.next() % 4) {
            case 0: text += "." + pick(names)
            case 1: text += "[" + formula(depth + 2) + "]"
            case 2: text += ".(" + formula(depth + 2) + ")"
            default: text += ".'" + pick(["total", "x y", "2026", "and"]) + "'"
            }
        }
        return text
    }

    /// A text changed here and there, or made of anything.
    mutating func damaged(_ text: String) -> String {
        var characters = Array(text)
        for _ in 0..<Int(1 + random.next() % 3) where !characters.isEmpty {
            let index = Int(random.next() % UInt64(characters.count))
            switch random.next() % 3 {
            case 0: characters.remove(at: index)
            case 1: characters.insert(pick(Array("()[]{}.,'\"“‘%=<>!+-*/&_ 9é\\")), at: index)
            default: characters = Array(characters[..<index])
            }
        }
        return String(characters)
    }

    mutating func bytes() -> String {
        let count = Int(random.next() % 60)
        return String(decoding: (0..<count).map { _ in UInt8(truncatingIfNeeded: random.next()) }, as: UTF8.self)
    }
}

@MainActor let generatorTests = Suite("Formulas made at random", [
    test("reading never crashes and never hangs, on any text, random bytes included") {
        var maker = FormulaMaker(random: SplitMix64(state: 7))
        var read = 0, refused = 0
        for round in 0..<6_000 {
            let text: String
            switch round % 3 {
            case 0: text = maker.bytes()
            case 1: text = maker.damaged(maker.formula())
            default: text = maker.formula()
            }
            if problem(reading: text) == nil { read += 1 } else { refused += 1 }
        }
        expect(read > 500 && refused > 500, "both are common: \(read) read, \(refused) refused")
    },
    test("a tree written out and read again is the tree, and what is written is the same again") {
        var maker = FormulaMaker(random: SplitMix64(state: 11))
        var checked = 0
        for _ in 0..<4_000 {
            let text = maker.formula()
            guard let tree = try? FormulaTree(reading: text) else { continue }
            let again = try FormulaTree(reading: tree.canonical)
            expectEqual(structure(again.root), structure(tree.root), text)
            expectEqual(again.canonical, tree.canonical, text)
            checked += 1
        }
        expect(checked > 1_000, "\(checked) formulas read")
    },
    test("working out twice comes to the same, and so does a world that isn't ready at random reads") {
        let board = Boards.orders()
        var maker = FormulaMaker(random: SplitMix64(state: 23))
        let shapes = ["acme", "globex", "initech", "o1", "o3", "o5"]
        var answered = 0, problems = 0
        for round in 0..<1_500 {
            let text = round % 4 == 0 ? maker.damaged(maker.formula()) : maker.formula()
            let shape = shapes[round % shapes.count]
            guard (try? FormulaTree(reading: text)) != nil else { continue }
            let first = board.evaluate(shape, FormulaText(text), several: true).outcome
            expectEqual(board.evaluate(shape, FormulaText(text), several: true).outcome, first, text)
            let slow = SlowWorld(board)
            var runs = 0, outcome: FormulaAnswer.Outcome?
            while outcome == nil, runs < 500 {
                runs += 1
                outcome = try? FormulaEvaluator().evaluate(FormulaText(text), for: board.id(shape), in: slow, allowsSeveral: true).outcome
            }
            expectEqual(outcome, first, "\(shape)  \(text)")
            if case .problem = first { problems += 1 } else { answered += 1 }
        }
        expect(answered > 100 && problems > 100, "\(answered) answered, \(problems) problems")
    },
    test("what is checked from names alone is a problem the formula has for every shape of the key") {
        let board = Boards.orders()
        var maker = FormulaMaker(random: SplitMix64(state: 31))
        let key = board.key(of: "acme")
        for _ in 0..<1_500 {
            let text = maker.formula()
            guard (try? FormulaTree(reading: text)) != nil, let slip = try FormulaChecker().problem(in: FormulaText(text), for: key, in: board) else { continue }
            expectEqual(slip.kind, .slip, text)
            expect(!slip.message.isEmpty, text)
        }
    },
])
