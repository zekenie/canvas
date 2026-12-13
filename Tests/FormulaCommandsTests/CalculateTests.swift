import Automation
import Canvas
import CanvasRPC
import CanvasTesting
import Formulas
import Foundation
import Queries
import TestKit
import Topology

// `canvas calculate`, run as the app's server runs it: what it takes (a formula alone, or a query before it, either from standard
// input), what it answers for each shape and for none, what `--why` adds, what it refuses and what it says when answers are
// still arriving. The shapes are CanvasTesting's, and the formulas read what every shape has: the values and rows a plugin
// gives shapes are that plugin's to test, and the skill's page runs them over the shipped app.

@MainActor let calculateTests = Suite("calculate", [
    test("its help: a query before a formula, one word is the formula, standard input for either, the functions this app has") {
        let h = try shelfHarness()
        let spec = try require(h.editor.registry.automationCommands.first { $0.name == "calculate" })
        expectEqual(spec.scope, .board)
        expectEqual(spec.positionals, ["query", "formula"])
        let arguments = Dictionary(uniqueKeysWithValues: spec.arguments.map { ($0.name, $0) })
        let query = try require(arguments["query"]), formula = try require(arguments["formula"])
        expect(query.isPositional && query.readsStandardInput && !query.isRequired)
        expect(formula.isPositional && formula.readsStandardInput && formula.isRequired)
        expectEqual(arguments["why"]?.value, .flag)
        expectEqual(arguments["limit"]?.defaultValue, 100)
        expectEqual(spec.params["properties"]?["limit"]?["maximum"], 1_000)
        expectEqual(spec.usage(), "canvas calculate [<query>|-] <formula>|- [--limit <number>] [--why] [--board <board>]")
        expectEqual(try spec.params(from: ["sum(a)"]), ["formula": "sum(a)"])
        expectEqual(try spec.params(from: ["chore", "sum(a)", "--why"]), ["query": "chore", "formula": "sum(a)", "why": true])
        expectEqual(try spec.params(from: ["--formula", "1", "chore"]), ["query": "chore", "formula": "1"], "a formula named leaves the word to the query")
        expectEqual(try spec.params(from: ["-"], standardInput: { "1 + 1\n" }), ["formula": "1 + 1\n"])
        let discussion = try require(spec.discussion)
        for function in FormulaFunctionTable.standard.functions { expect(discussion.contains(": \(function.gives)."), function.name) }
        expect(discussion.contains("sum: the total of its numbers; 0 for none."), discussion)
        expect(discussion.contains("round takes a number and how many places: a number to some places, none by default."), "one that takes more than values says what")
        expect(discussion.contains("twice: its number times two."), "a plugin's function, which only the finished registry has")
        expectEqual(formula.waits, 60, "a formula may read the whole file, after its query has taken its time")
        expect(discussion.contains("reference/formulas.md") && discussion.contains("standard input"))
    },
    test("a formula alone has one answer, read from no shape; nothing is drawn, and no step is made") {
        let h = try shelfHarness()
        let file = h.editor.file
        let answer = try answered(["calculate", "twice(1 + 2 * 3) & ' ' & (2026-12-12 - 2026-12-01)"], on: h)
        expectEqual(answer, ["formula": "twice(1 + 2 * 3) & ' ' & (2026-12-12 - 2026-12-01)", "answer": "14 11"])
        expectEqual(try answered(["calculate", "count({chore})"], on: h)["answer"], 3, "a query in braces reads the file")
        expectEqual(try answered(["calculate", "today"], on: h)["answer"], "2026-12-12", "a day is as it is written")
        expectEqual(try answered(["calculate", "1 / 0"], on: h)["answer"], .null, "a blank, as a list with nothing in it is")
        expectEqual(try answered(["calculate", "{pocket}"], on: h)["answer"], ["id": .string(uuid(2)), "title": "Pantry"], "a shape is its id and title")
        expectEqual(try answered(["calculate", "{chore}"], on: h)["answer"]?.arrayValue?.count, 3, "and several are a list")
        expectEqual(try answered(["calculate", "count({chore}) > 2 and yes"], on: h)["answer"], true)
        expectEqual(h.editor.file, file)
        expect(!h.editor.undoHistory.canUndo, "no step")
    },
    test("a query lists each shape it finds, in file order, with its answer; --limit works it out for the first and says there were more") {
        let h = try shelfHarness()
        let answer = try answered(["calculate", "chore", "title & '!'"], on: h)
        expectEqual(rowIDs(answer), [uuid(1), uuid(11), uuid(12)])
        expectEqual(answer["rows"]?.arrayValue?.map { $0["answer"] }, ["Alpha!", "Beta!", "Gamma!"])
        expectEqual(answer["rows"]?.arrayValue?.map { $0["title"] }, ["Alpha", "Beta", "Gamma"])
        expectEqual(answer["query"], "chore")
        expectEqual(answer["formula"], "title & '!'")
        expectEqual(answer["count"], 3)
        expectEqual(answer["warnings"], nil)
        expectEqual(answer["pending"], nil, "all came")
        let limited = try answered(["calculate", "chore", "title & ''", "--limit", "2"], on: h)
        expectEqual(rowIDs(limited), [uuid(1), uuid(11)])
        expectEqual(limited["count"], 3)
        expectEqual(limited["warnings"]?.arrayValue?.map { $0["reason"] }, ["limited"])
        expectEqual(try answered(["calculate", "-"], on: h, input: "twice(21)\n")["answer"], 42, "a formula from standard input, and no shape")
        expectEqual(try answered(["calculate", "-", "count(inside)"], on: h, input: "pocket\n")["rows"]?.arrayValue?.map { $0["answer"] }, [2], "a query from it")
    },
    test("--why says what each answer was read from: the shapes, and the ones left out; a shape that is read is never one that is left out") {
        let h = try shelfHarness()
        let answer = try answered(["calculate", #""Pantry""#, "count(inside)", "--why"], on: h)
        let row = try require(answer["rows"]?.arrayValue?.first)
        expectEqual(row["answer"], 2)
        expectEqual(row["read"], [["id": .string(uuid(11)), "title": "Beta"], ["id": .string(uuid(12)), "title": "Gamma"]])
        expectEqual(row["leftOut"], nil)
        expectEqual(row["formula"], nil, "it is no value's name")
        expectEqual(try answered(["calculate", "1 + 1", "--why"], on: h)["read"], [])
        let none = try answered(["calculate", "chore", "count(inside)", "--why"], on: h)
        expectEqual(none["rows"]?.arrayValue?.map { $0["read"] }, [[], [], []], "nothing is in a chore")
    },
    test("an answer is what the formula comes to for each shape: several things are a list, and a shape is itself") {
        let h = try shelfHarness()
        let inside = try answered(["calculate", "*", "inside"], on: h)["rows"]?.arrayValue
        let beta: JSON = ["id": .string(uuid(11)), "title": "Beta"], gamma: JSON = ["id": .string(uuid(12)), "title": "Gamma"]
        expectEqual(inside?.first { $0["id"] == .string(uuid(2)) }?["answer"], [beta, gamma])
        expectEqual(inside?.first { $0["id"] == .string(uuid(1)) }?["answer"], .null, "nothing is in a chore")
        expectEqual(try answered(["calculate", "pocket", "inside.title"], on: h)["rows"]?.arrayValue?.map { $0["answer"] }, [["Beta", "Gamma"]])
        expectEqual(try answered(["calculate", "pocket", "first(inside)"], on: h)["rows"]?.arrayValue?.map { $0["answer"] }, [beta])
        let why = try answered(["calculate", "pocket", "inside", "--why"], on: h)["rows"]?.arrayValue?.first
        expectEqual(why?["answer"], [beta, gamma], "and why says the same")
        expectEqual(why?["read"], [beta, gamma])
    },
    test("a title in braces that two shapes have is both, and a very large number, a very small one and words with quotes in are written as they are") {
        let h = try shelfHarness()
        h.editor.transact { $0.insert(chore(id(4), caption: "Alpha")) }
        expectEqual(try answered(["calculate", #"{"Alpha"}"#], on: h)["answer"]?.arrayValue?.map { $0["id"] }, [.string(uuid(1)), .string(uuid(4))])
        expectEqual(try answered(["calculate", "pocket", #"count({"Alpha"})"#], on: h)["rows"]?.arrayValue?.map { $0["answer"] }, [2])
        expectEqual(try answered(["calculate", "1000000000000 * 1000000000000 * 1000000000000"], on: h)["answer"], 1e36)
        expectEqual(try answered(["calculate", "1 / 4000000000000"], on: h)["answer"], 2.5e-13)
        expectEqual(try answered(["calculate", "-"], on: h, input: "'say \"' & \"it's\"\n")["answer"], "say \"it's")
    },
    test("a row lists the first hundred of what was read, of what was left out and of an answer, and how many there were") {
        let many = (0 ..< 150).map { chore(id(1_000 + $0), caption: "Number \($0)") }
        let h = try shelfHarness(file: CanvasFile(root: CanvasDocument(shapes: [pocket(id(2), caption: "Pantry")]), children: [id(2): CanvasDocument(shapes: many)]))
        let row = try require(try answered(["calculate", "pocket", "inside", "--why"], on: h)["rows"]?.arrayValue?.first)
        expectEqual(row["answer"]?.arrayValue?.count, 100)
        expectEqual(row["answerCount"], 150)
        expectEqual(row["read"]?.arrayValue?.count, 100)
        expectEqual(row["read"]?.arrayValue?.first?["title"], "Number 0")
        expectEqual(row["readCount"], 150)
        expectEqual(row["leftOut"], nil)
        let none = try require(try answered(["calculate", "pocket", "count(inside[title = 'Beta'])", "--why"], on: h)["rows"]?.arrayValue?.first)
        expectEqual(none["answer"], 0)
        expectEqual(none["read"], [])
        expectEqual(none["readCount"], nil, "said only where there are more")
        expectEqual(none["leftOut"]?.arrayValue?.count, 100)
        expectEqual(none["leftOutCount"], 150)
    },
    test("why a day was read is nothing of a shape's") {
        let h = try shelfHarness()
        let row = try answered(["calculate", "chore", "today", "--why"], on: h)["rows"]?.arrayValue?.first
        expectEqual(row?["answer"], "2026-12-12")
        expectEqual(row?["read"], [])
    },
    test("a formula that reads nothing of the shape is worked out once, however many shapes a query finds") {
        let many = (0 ..< 120).map { chore(id(1_000 + $0), caption: "Number \($0)") }
        let h = try shelfHarness(file: CanvasFile(root: CanvasDocument(shapes: many)))
        let formulas = try require(h.editor.formulas), before = formulas.work
        let answer = try answered(["calculate", "chore", "title & ' of ' & count({chore})", "--limit", "1000"], on: h)
        expectEqual(answer["rows"]?.arrayValue?.count, 120)
        expectEqual(answer["rows"]?.arrayValue?.last?["answer"], "Number 119 of 120")
        // The answers are told before the run that worked them out is home, and its work is counted as it comes home.
        _ = spinRunLoop(until: { formulas.work.formulas > before.formulas }, timeout: 5)
        expectEqual(formulas.work.lists - before.lists, 1)
        expectEqual(formulas.work.formulas - before.formulas, 1)
    },
    test("what is read is gone through off the main actor: ten thousand shapes read, and a thousand explained, take it little time") {
        let many = (0 ..< 10_000).map { chore(id(1_000 + $0), caption: "Number \($0)") }
        let h = try shelfHarness(file: CanvasFile(root: CanvasDocument(shapes: [pocket(id(2), caption: "Pantry")]), children: [id(2): CanvasDocument(shapes: many)]))
        _ = try answered(["calculate", "1"], on: h)
        var answer: JSON = .null
        let one = try threadCPUTime { answer = try answered(["calculate", "pocket", "count(inside)", "--why"], on: h) }
        expectEqual(answer["rows"]?.arrayValue?.first?["readCount"], 10_000)
        expect(one < .milliseconds(60), "\(one)")
        let each = try threadCPUTime { answer = try answered(["calculate", "chore", "title & ''", "--why", "--limit", "1000"], on: h) }
        expectEqual(answer["rows"]?.arrayValue?.count, 1_000)
        expect(each < .milliseconds(600), "\(each)")
    },
    test("a shape deleted before its answer came has no row, and isn't counted") {
        let h = try shelfHarness()
        // The run that has the answers is stopped until the shape has gone.
        let formulas = try require(h.editor.formulas)
        formulas.cutsRuns = { 0 }
        let pending = try start(["calculate", "chore", "title & '!'"], on: h)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        expect(pending.result == nil, "it waits")
        h.editor.transact { $0.delete(inFile: [id(11)]) }
        formulas.cutsRuns = nil
        guard case .success(let answer) = try finish(pending) else { throw RequireFailed() }
        expectEqual(rowIDs(answer), [uuid(1), uuid(12)])
        expectEqual(answer["rows"]?.arrayValue?.map { $0["answer"] }, ["Alpha!", "Gamma!"])
        expectEqual(answer["count"], 2)
    },
    test("a formula that can't be read is refused before anything is worked out, saying where; a name nothing is called, and a shape's own trouble") {
        let h = try shelfHarness()
        let unread = try refused(["calculate", "chore", "sum(inside"], on: h)
        expectEqual(unread.reason, "bad_formula")
        expectEqual(unread.data?["statement"], "sum(inside")
        expect(unread.data?["column"] != nil && unread.data?["length"] != nil, "where")
        let named = try refused(["calculate", "chore", "count(insid)"], on: h)
        expectEqual(named.reason, "bad_formula")
        expectEqual(named.message, "Nothing is called “insid”.")
        expectEqual(named.hint, "did you mean inside?")
        expectEqual(named.data?["column"], 7)
        expectEqual(named.data?["length"], 5)
        let alone = try refused(["calculate", "count(inside)"], on: h)
        expectEqual(alone.reason, "bad_formula")
        expectEqual(alone.message, "“inside” is read from a shape.")
        expectEqual(alone.hint, "put a query before the formula, to say which shapes")
        expectEqual(try refused(["calculate", "chore", ""], on: h).reason, "invalid_params")
        // Where it is, in a part that reads nothing of the shape too, and whatever is written before it.
        let deep = try refused(["calculate", "chore", "'👩‍👩‍👧 é 日本' & count({chore}.(nonesuch(1)))"], on: h)
        expectEqual(deep.message, "There is no “nonesuch”.")
        expectEqual(deep.data?["column"], 27)
        expectEqual(deep.data?["length"], 8)
        // What one shape can't do is that shape's, in its row, and no refusal.
        let some = try answered(["calculate", "chore", "title * 2"], on: h)
        expectEqual(some["rows"]?.arrayValue?.map { $0["problem"]?.stringValue }, ["“Alpha” isn’t a number.", "“Beta” isn’t a number.", "“Gamma” isn’t a number."])
        expectEqual(some["rows"]?.arrayValue?.map { $0["answer"] }, [nil, nil, nil])
    },
    test("a query's refusal is the query's, where it is in the query") {
        let h = try shelfHarness()
        let error = try refused(["calculate", #""Nobody""#, "1"], on: h)
        expectEqual(error.reason, "unknown_title")
        expectEqual(error.data?["statement"], #""Nobody""#)
    },
    test("it waits for answers still arriving, and goes on after two seconds saying pending") {
        let h = try shelfHarness()
        let topology = try require(h.editor.topology)
        let source = topology.keepsSettling { true }
        let pending = try start(["calculate", "chore", "title & ''"], on: h)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        expect(pending.result == nil, "it waits")
        h.scheduler.advance(by: .milliseconds(1_999))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        expect(pending.result == nil, "for two seconds")
        h.scheduler.advance(by: .milliseconds(1))
        guard case .success(let answer) = try finish(pending) else { throw RequireFailed() }
        expectEqual(answer["pending"], true)
        expectEqual(answer["count"], 3)
        source.cancel()
        expectEqual(try answered(["calculate", "chore", "title & ''"], on: h)["pending"], nil, "answers that have come leave it out")
    },
])
