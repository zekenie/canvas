import AppKit
@_spi(Host) import Canvas
import FormulaWords
import Formulas
import Foundation
import LanguageModels
import QueryTranslation
import ShippedTesting
import TestKit

// Formulas from words against the real model (FORMULA_LIVE=1 only: test.sh never sets it, and nothing else here reaches the network):
// each case of scripts/formula-prompts/cases.tsv on its board, drawn by `canvas draw`'s engine in an editor of the shipped plugins, its words
// asked as the field asks them (`editor.formulaWords`: the product's prompt, the model and settings `--ask` has, the second asking), and the
// formula it gets worked out on the shapes the case names and held to what a reference formula comes to there, so any formula that
// comes to the same passes. scripts/formula-prompts/README.md says how to run it and read what it prints. Without FORMULA_LIVE, only
// the cases' own check runs: each board draws, and each reference comes to what the case says.

let formulaCasesPath = "scripts/formula-prompts/cases.tsv"
let formulaResultsPath = "scripts/formula-prompts/results.tsv"

/// A case of the evaluation: a row of cases.tsv.
struct FormulaEvalCase: Sendable {
    static let categories = ["sums", "counts", "tests", "days", "words", "arrows", "places", "names", "typed", "nothing"]

    let id: String
    let board: FormulaWordsBoard
    /// The value the formula is for, a field of a type of the board or a name that is none yet.
    let slot: String
    let words: String
    /// The shapes it is worked out on by title; the first is the sample the model is told the values of.
    let on: [String]
    /// A formula that is right, or nil where the words ask for nothing a formula can be.
    let reference: String?
    /// What it comes to on each, by title, where that doesn't depend on the day; nil for none said.
    let expected: [String: String]?
    let category: String
}

/// The cases, in the file's order; the test fails for a row it can't read.
@MainActor
func formulaEvalCases() throws -> [FormulaEvalCase] {
    let lines = try String(contentsOfFile: formulaCasesPath, encoding: .utf8).split(separator: "\n").map(String.init)
    _ = try require(lines.first == "id\tboard\tslot\twords\ton\treference\texpected\tcategory" ? true : nil, "\(formulaCasesPath)'s header")
    return try lines.dropFirst().filter { !$0.isEmpty }.map { line in
        let cells = line.components(separatedBy: "\t")
        _ = try require(cells.count == 8 ? true : nil, "eight columns: \(line)")
        let board = try require(FormulaWordsBoard(rawValue: cells[1]), "a board: \(line)")
        let expected: [String: String]? = cells[6] == "-" ? nil : Dictionary(uniqueKeysWithValues: try cells[6].components(separatedBy: "; ").map { pair in
            let parts = try require(pair.range(of: "=").map { (String(pair[..<$0.lowerBound]), String(pair[$0.upperBound...])) }, "title=answer: \(pair)")
            return parts
        })
        return FormulaEvalCase(id: cells[0], board: board, slot: cells[2], words: cells[3], on: cells[4].components(separatedBy: ", "),
                               reference: cells[5] == "CANNOT" ? nil : cells[5], expected: expected, category: cells[7])
    }
}

/// How an answer is written in a case's `expected`: a number, `yes`, `no`, `blank`, a day `2026-12-31`, else words.
func formulaValue(written text: String) -> FormulaValue {
    if text == "blank" { return .blank }
    if text == "yes" || text == "no" { return .yes(text == "yes") }
    if let day = FormulaDay(iso: text) { return .day(day) }
    if let number = Double(text) { return .number(number) }
    return .text(text)
}

/// Whether two answers are the same where a person reads them: a number to its sixth place, words whatever their case, a blank and
/// nothing.
func sameAnswer(_ a: FormulaValue?, _ b: FormulaValue?) -> Bool {
    switch (a ?? .blank, b ?? .blank) {
    case (.number(let a), .number(let b)): return abs(a - b) <= 1e-6 * max(1, abs(b))
    case (.text(let a), .text(let b)): return a.lowercased() == b.lowercased()
    case let (a, b): return a == b
    }
}

/// One run of a case: what the model wrote each time it was asked, whether the formula passed, after the second asking or not, what went
/// wrong, how long the question took, the tokens it took in and wrote, and how many times it was asked again after the API failed it.
struct FormulaEvalRun: Sendable {
    let caseID: String
    let category: String
    let run: Int
    let answers: [String]
    let passed: Bool
    let repaired: Bool
    let note: String
    let milliseconds: Int
    let inputTokens: Int
    let outputTokens: Int
    var retries = 0

    var firstTry: Bool { passed && !repaired }
}

/// Asks a case's words `runs` times on its board, as the field does, and scores each formula.
@MainActor
func runFormulaCase(_ evalCase: FormulaEvalCase, runs: Int, style: AskStyle) async -> [FormulaEvalRun] {
    let viaClaudeCode = ProcessInfo.processInfo.environment["FORMULA_VIA"] == "claude-code"
    let recorder = RecordingModel(viaClaudeCode ? ClaudeCodeModel() : AnthropicModel())
    func broken(_ note: String) -> [FormulaEvalRun] {
        [FormulaEvalRun(caseID: evalCase.id, category: evalCase.category, run: 1, answers: [], passed: false, repaired: false, note: note,
                        milliseconds: 0, inputTokens: 0, outputTokens: 0)]
    }
    let desk: WordsDesk
    do {
        desk = try WordsDesk(model: recorder, style: style, drawing: evalCase.board.scripts(for: evalCase.slot))
    } catch {
        return broken("the board doesn't draw: \(error)")
    }
    defer { desk.close() }
    var shapes: [(title: String, id: ShapeID)] = []
    var reference: [ShapeID: FormulaValue?] = [:]
    do {
        for title in evalCase.on { shapes.append((title, try await desk.shape(titled: title))) }
        if let formula = evalCase.reference {
            for shape in shapes { reference[shape.id] = try await desk.answer(formula, filling: evalCase.slot, on: shape.id) }
        }
    } catch {
        return broken("its shapes aren't all on its board: \(error)")
    }
    var done: [FormulaEvalRun] = []
    for run in 1...max(runs, 1) {
        var retries = 0
        var before: Int, elapsed: Duration, outcome: Result<String, FormulaWordsProblem>
        repeat {
            if retries > 0 { try? await Task.sleep(for: apiRetryWait * (1 << (retries - 1))) }
            before = recorder.calls.count
            let start = ContinuousClock.now
            do {
                outcome = try await desk.ask(evalCase.words, filling: evalCase.slot, on: evalCase.on[0])
            } catch {
                outcome = .failure(.unavailable)
            }
            elapsed = ContinuousClock.now - start
            retries += 1
        } while retries <= apiRetries && (try? outcome.get()) == nil && recorder.calls[before...].contains(where: failedForTheAPI)
        retries -= 1
        let calls = recorder.calls[before...]
        let answers = calls.map { call in
            switch call {
            case .success(let response): response.text.replacingOccurrences(of: "\n", with: " ⏎ ").replacingOccurrences(of: "\t", with: " ")
            case .failure(let error): "(\(error.message))"
            }
        }
        var passed = false, note = ""
        switch (outcome, evalCase.reference) {
        case (.failure(.cannot), nil):
            passed = true
        case (.failure(let problem), _):
            note = problem.words ?? "cancelled"
        case (.success(let formula), nil):
            note = "wrote a formula where none is meant: \(formula)"
        case (.success(let formula), _?):
            var wrong: [String] = []
            for shape in shapes {
                let got = (try? await desk.answer(formula, filling: evalCase.slot, on: shape.id)) ?? nil
                let wanted = reference[shape.id] ?? nil
                if got == nil || !sameAnswer(got, wanted) {
                    wrong.append("\(shape.title): \(got?.shown() ?? "a problem") for \(wanted?.shown() ?? "a problem")")
                }
            }
            passed = wrong.isEmpty
            note = wrong.joined(separator: "; ")
        }
        let responses = calls.compactMap { try? $0.get() }
        done.append(FormulaEvalRun(caseID: evalCase.id, category: evalCase.category, run: run, answers: answers, passed: passed, repaired: calls.count > 1,
                                   note: note, milliseconds: Int(elapsed / .milliseconds(1)), inputTokens: responses.reduce(0) { $0 + $1.inputTokens },
                                   outputTokens: responses.reduce(0) { $0 + $1.outputTokens }, retries: retries))
    }
    return done
}

/// The cases a round has yet to ask, taken one at a time by the few asking at once, and the runs they've done.
@MainActor
final class FormulaEvalLine {
    private var waiting: ArraySlice<FormulaEvalCase>
    var finished: [FormulaEvalRun] = []

    init(_ cases: [FormulaEvalCase]) { waiting = cases[...] }

    func take() -> FormulaEvalCase? { waiting.popFirst() }
}

/// A line of totals over some runs: how many passed on the first try and after the second asking, how long the question took (p50, p90), and
/// the tokens a run took in and wrote, on average.
private func tally(_ runs: [FormulaEvalRun]) -> String {
    let first = runs.filter(\.firstTry).count, passed = runs.filter(\.passed).count
    let latencies = runs.map(\.milliseconds)
    let tokensIn = runs.isEmpty ? 0 : runs.reduce(0) { $0 + $1.inputTokens } / runs.count
    let tokensOut = runs.isEmpty ? 0 : runs.reduce(0) { $0 + $1.outputTokens } / runs.count
    return "\(runs.count) runs, first try \(first) (\(percent(first, of: runs.count))%), after the second asking \(passed) (\(percent(passed, of: runs.count))%), "
        + "failed \(runs.count - passed); p50 \(percentile(latencies, 0.5)) ms, p90 \(percentile(latencies, 0.9)) ms; mean tokens \(tokensIn) in, \(tokensOut) out"
}

@MainActor let formulaWordsLiveTests = Suite("Formulas from words, live", [
    test("the cases: each board draws, and each reference comes to what its case says on the shapes it names") {
        let cases = try formulaEvalCases()
        expect(cases.count >= 40, "forty cases at least")
        expectEqual(Set(cases.map(\.id)).count, cases.count, "each case has an id of its own")
        expect(cases.filter { $0.category == "typed" }.count >= 10, "ten are asked as a person types")
        expect(cases.filter { $0.reference == nil }.count >= 5, "five ask for nothing a formula can be")
        let dumps = ProcessInfo.processInfo.environment["FORMULA_DUMP"] == "1"
        for evalCase in cases {
            do {
                let desk = try WordsDesk(model: ScriptedLanguageModel(), drawing: evalCase.board.scripts(for: evalCase.slot))
                defer { desk.close() }
                expect(FormulaEvalCase.categories.contains(evalCase.category), "\(evalCase.id): no category \(evalCase.category)")
                var shapes: [(title: String, id: ShapeID)] = []
                for title in evalCase.on { shapes.append((title, try awaitResult { try await desk.shape(titled: title) })) }
                guard let reference = evalCase.reference else {
                    expectEqual(evalCase.category, "nothing", "\(evalCase.id): only a case that asks for nothing has none")
                    continue
                }
                let key = try desk.names(of: shapes[0].id)
                let formulas = try require(desk.editor.formulas)
                expectEqual(formulas.problem(with: FormulaText(reference, order: .labelsFirst), for: key), nil, "\(evalCase.id): \(reference) reads")
                for shape in shapes {
                    let value = try awaitResult(timeout: 30) { try await desk.answer(reference, filling: evalCase.slot, on: shape.id) }
                    if dumps { print("\(evalCase.id) \(shape.title): \(value?.shown() ?? "a problem")") }
                    if let expected = evalCase.expected?[shape.title] {
                        expect(sameAnswer(value, formulaValue(written: expected)), "\(evalCase.id) \(shape.title): \(reference) comes to \(value?.shown() ?? "a problem"), not \(expected)")
                    } else if evalCase.expected == nil {
                        expect(value != nil, "\(evalCase.id) \(shape.title): \(reference) comes to a problem")
                    }
                }
            }
        }
    },

    test("with FORMULA_LIVE=1: each case asked as the field asks it, scored by what its formula comes to") {
        let environment = ProcessInfo.processInfo.environment
        guard environment["FORMULA_LIVE"] == "1" else { return }
        guard environment["FORMULA_VIA"] == "claude-code" || AnthropicKeyStore.standard.hasKey else {
            return expect(false, "no key: save one in Infinite Canvas › Settings…, or ask through Claude Code (FORMULA_VIA=claude-code)")
        }
        let runs = max(Int(environment["FORMULA_RUNS"] ?? "") ?? 3, 1)
        let jobs = max(Int(environment["FORMULA_JOBS"] ?? "") ?? 4, 1)
        // The model `--ask` ships with, unless FORMULA_MODEL names another.
        var style = environment["FORMULA_MODEL"].flatMap { $0.isEmpty ? nil : AskStyle.named($0) } ?? AskStyle.shipped
        if let effort = environment["FORMULA_EFFORT"], !effort.isEmpty { style.effort = effort }
        let model = style.model ?? AnthropicModel.haiku
        let only = environment["FORMULA_CASES"].map { Set($0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }) }
        let cases = try formulaEvalCases().filter { only?.contains($0.id) ?? true }
        if let only { expectEqual(Set(cases.map(\.id)), only, "FORMULA_CASES names cases there are") }
        let settings: [String?] = [style.temperature.map { "temperature \($0)" }, "\(style.maxTokens) tokens", style.effort.map { "effort \($0)" },
                        style.fallbacks.map { "fallbacks \($0.rawValue)" }]
        print("── \(cases.count) cases × \(runs) runs on \(model) (\(settings.compactMap { $0 }.joined(separator: ", "))), \(jobs) at a time")

        // Each case on a board of its own, a few at a time; its runs one after another.
        let line = FormulaEvalLine(cases)
        let workers = (0..<min(jobs, cases.count)).map { _ in
            Task { @MainActor in
                while let next = line.take() {
                    let done = await runFormulaCase(next, runs: runs, style: style)
                    line.finished += done
                    print("   \(next.id): \(done.filter(\.passed).count) of \(done.count) passed")
                }
            }
        }
        let order = Dictionary(uniqueKeysWithValues: cases.enumerated().map { ($1.id, $0) })
        let all = try awaitResult(timeout: Double(cases.count * runs) * 70 + 120) { () async -> [FormulaEvalRun] in
            for worker in workers { await worker.value }
            return line.finished
        }.sorted { (order[$0.caseID] ?? 0, $0.run) < (order[$1.caseID] ?? 0, $1.run) }

        print("── cases")
        for evalCase in cases {
            let own = all.filter { $0.caseID == evalCase.id }
            print("\(evalCase.id) \(evalCase.category.padding(toLength: 8, withPad: " ", startingAt: 0)) "
                + "\(own.filter(\.firstTry).count)/\(own.count) first try, \(own.filter { $0.passed && $0.repaired }.count) asked again, "
                + "\(own.filter { !$0.passed }.count) failed; p50 \(percentile(own.map(\.milliseconds), 0.5)) ms  “\(evalCase.words)”")
            for run in own where !run.firstTry {
                let formulas = run.answers.map { "`\($0)`" }.joined(separator: " then ")
                print("     run \(run.run) \(run.passed ? "asked again" : "FAILED"): \(formulas)\(run.note.isEmpty ? "" : ": \(run.note)")")
            }
        }
        print("── by category")
        var categoriesPassing = true
        for category in FormulaEvalCase.categories {
            let own = all.filter { $0.category == category }
            guard !own.isEmpty else { continue }
            print("\(category.padding(toLength: 8, withPad: " ", startingAt: 0)) \(tally(own))")
            if !atLeast(90, own.filter(\.passed).count, of: own.count) { categoriesPassing = false }
        }
        print("── all: \(tally(all))")
        let retried = all.filter { $0.retries > 0 }
        if !retried.isEmpty { print("── \(retried.count) runs asked again after the API failed them (\(retried.reduce(0) { $0 + $1.retries }) times in all)") }

        // The bar (scripts/formula-prompts/README.md), held only on a round of every case: every run of an ordinary case passes,
        // and every run of a case that asks for nothing a formula can be.
        let passed = all.filter(\.passed).count, first = all.filter(\.firstTry).count
        let ordinary = Set(cases.filter { $0.category != "typed" && $0.category != "nothing" }.map(\.id))
        let steady = all.filter { ordinary.contains($0.caseID) }.allSatisfy(\.passed)
        let met = atLeast(95, passed, of: all.count) && atLeast(80, first, of: all.count) && categoriesPassing && steady
        print("── the bar (95% after the second asking, 80% first try, 90% each category, every run of an ordinary case): " + (met ? "met" : "missed")
            + (only == nil ? "" : " (a subset: not held)"))
        if only == nil {
            expect(met, "the bar: \(passed) of \(all.count) after the second asking, \(first) first try, every category \(categoriesPassing ? "" : "not ")at 90%, "
                + "the ordinary cases \(steady ? "all" : "not all") passing")
        }

        if let round = environment["FORMULA_EVAL_OUT"], !round.isEmpty {
            let header = "round\tcase\tmodel\trun\tfirst_try\tasked_again\tpass\tformula\tsecond_formula\tms\tinput_tokens\toutput_tokens\n"
            let rows = all.map { run in
                [round, run.caseID, model, "\(run.run)", run.firstTry ? "1" : "0", run.repaired ? "1" : "0", run.passed ? "1" : "0",
                 run.answers.first ?? "", run.answers.dropFirst().first ?? "", "\(run.milliseconds)", "\(run.inputTokens)", "\(run.outputTokens)"]
                    .joined(separator: "\t") + "\n"
            }.joined()
            let existing = (try? String(contentsOfFile: formulaResultsPath, encoding: .utf8)) ?? ""
            try (existing.isEmpty ? header : existing).appending(rows).write(toFile: formulaResultsPath, atomically: true, encoding: .utf8)
            print("── \(all.count) rows appended to \(formulaResultsPath) as round \(round)")
        }
    },
])
