import AppKit
@_spi(Host) import Canvas
import FormulaWords
import Formulas
import Foundation
import LanguageModels
import LanguageRules
import QueryTranslation
import ShippedTesting
import TestKit
import Types

// A rule's sentence made into a formula against the real model (RULE_FORMULAS_LIVE=1 only: test.sh never sets it, and nothing else here
// reaches the network): each case of scripts/language-rules/calc-cases.tsv is a sentence typed in its type's Rules tab on a board of cars,
// tasks, orders, claims, listings or votes, written as the tab writes it, the model asked as the app asks it (the product's words, the model and
// settings `--ask` has, the second asking). A rule that needs no judging passes when its formula says what a reference formula says of the
// shapes the case names; one that has to be judged passes only when the model writes none. The failure that matters is a judged rule
// turned into a formula, which nobody would be told of: the bar allows none. Without RULE_FORMULAS_LIVE, the cases themselves are checked:
// each board draws, and each reference is a yes or no on the shapes named. scripts/language-rules/README.md says how to run it.

private let casesPath = "scripts/language-rules/calc-cases.tsv"

/// A row of the cases.
private struct RuleCase: Sendable {
    let id: String
    let board: String
    /// The type the rule is written on, by title.
    let type: String
    let says: String
    /// The formula it had under another sentence, when it has one.
    let had: String?
    /// The shapes the formula is worked out on, by title.
    let on: [String]
    /// A formula that is right; nil for a rule that has to be judged.
    let reference: String?
    let category: String
}

@MainActor private func ruleCases() throws -> [RuleCase] {
    let lines = try String(contentsOfFile: casesPath, encoding: .utf8).split(separator: "\n").map(String.init)
    _ = try require(lines.first == "id\tboard\ttype\tsentence\thad\ton\treference\tcategory" ? true : nil, "\(casesPath)'s header")
    return try lines.dropFirst().map { line in
        let cells = line.components(separatedBy: "\t")
        _ = try require(cells.count == 8 ? true : nil, "eight columns: \(line)")
        return RuleCase(id: cells[0], board: cells[1], type: cells[2], says: cells[3], had: cells[4] == "-" ? nil : cells[4],
                        on: cells[5] == "-" ? [] : cells[5].components(separatedBy: ", "), reference: cells[6] == "JUDGED" ? nil : cells[6], category: cells[7])
    }
}

/// The prototype's listings, a few of them, whose sellers' words their rules are about; and its votes, arrows from a member to a bill.
private let ownBoards = [
    "listings": #"""
    sticky-note "Listing" schema: "{\"type\": \"object\", \"properties\": {\"year\": {\"type\": \"number\"}, \"model\": {\"type\": \"string\"}, \"mileage\": {\"type\": \"number\"}, \"price\": {\"type\": \"number\"}, \"description\": {\"type\": \"string\"}}}"
    sticky-note "Vintage" right of "Listing" is: "Listing" schema: "{\"type\": \"object\", \"properties\": {}}"
    sticky-note "2019 Toyota Camry SE" below "Listing" is: "Listing" fieldValues: {"year": 2019, "model": "Camry", "mileage": 61000, "price": 17900, "description": "One owner, clean title, 61k mostly highway miles."}
    sticky-note "2015 Toyota RAV4 XLE" below "2019 Toyota Camry SE" is: "Listing" fieldValues: {"year": 2015, "model": "RAV4", "mileage": 118000, "price": 11200, "description": "Runs and drives great. Small dent in the rear bumper, otherwise clean."}
    sticky-note "1967 Ford Mustang Coupe" below "Vintage" is: "Vintage" fieldValues: {"year": 1967, "model": "Mustang", "mileage": 96000, "price": 39000, "description": "Original paint with honest patina and some surface rust on the rockers."}
    """#,
    // Amounts, days and deposits on both sides of the numbers rules give, and on them: 500, 30 days back, 14 days apart, a tenth.
    "claims": #"""
    sticky-note "Claim" schema: "{\"type\": \"object\", \"properties\": {\"amount\": {\"type\": \"number\"}, \"deposit\": {\"type\": \"number\"}, \"filed\": {\"type\": \"string\", \"format\": \"date\"}, \"closed\": {\"type\": \"string\", \"format\": \"date\"}, \"status\": {\"type\": \"string\", \"enum\": [\"Open\", \"Paid\", \"Denied\"]}, \"approved\": {\"type\": \"boolean\"}, \"priority\": {\"type\": \"number\"}, \"notes\": {\"type\": \"string\"}}}"
    sticky-note "Roof" below "Claim" is: "Claim" fieldValues: {"amount": 500, "deposit": 50, "filed": "2026-11-12", "closed": "2026-11-26", "status": "Open", "approved": true, "priority": 3, "notes": "Hail, seen by the adjuster on the 14th."}
    sticky-note "Window" right of "Roof" is: "Claim" fieldValues: {"amount": 501, "deposit": 51, "filed": "2026-11-11", "closed": "2026-11-26", "status": "Denied", "approved": false, "priority": 1, "notes": "A ball, by the neighbor's account."}
    sticky-note "Fence" right of "Window" is: "Claim" fieldValues: {"amount": 1001, "deposit": 100, "filed": "2026-12-13", "status": "Paid", "approved": true, "priority": 4, "notes": "The storm of the 9th."}
    sticky-note "Boiler" right of "Fence" is: "Claim" fieldValues: {"amount": 1000, "deposit": 100, "filed": "2026-12-01", "closed": "2026-12-01", "status": "Paid", "approved": true, "priority": 2, "notes": "Wear, argued to be frost."}
    """#,
    "votes": #"""
    sticky-note "Member" schema: "{\"type\": \"object\", \"properties\": {\"party\": {\"type\": \"string\"}, \"district\": {\"type\": \"string\"}}}"
    sticky-note "Vote" right of "Member" relationship: true schema: "{\"type\": \"object\", \"properties\": {\"vote\": {\"type\": \"string\", \"enum\": [\"Yea\", \"Nay\"]}}}"
    sticky-note "Bill" right of "Vote" schema: "{\"type\": \"object\", \"properties\": {\"number\": {\"type\": \"string\"}, \"passed\": {\"type\": \"boolean\"}}}"
    edge "Member" -> "Vote" text: "votes"
    edge "Vote" -> "Bill" text: "voted on by"
    sticky-note "Lloyd Smucker" below "Member" is: "Member" fieldValues: {"party": "Republican", "district": "PA-11"}
    sticky-note "Limit, Save, Grow Act" below "Bill" is: "Bill" fieldValues: {"number": "H.R. 2811", "passed": true}
    edge "Lloyd Smucker" -> "Limit, Save, Grow Act" is: "Vote" fieldValues: {"vote": "Yea"}
    """#,
]

/// A case's board, in an editor of what ships.
@MainActor
private func desk(for one: RuleCase, model: any LanguageModel, style: AskStyle? = nil) throws -> WordsDesk {
    let scripts = try ownBoards[one.board].map { [$0] } ?? require(FormulaWordsBoard(rawValue: one.board), "a board: \(one.board)").scripts(for: "")
    return try WordsDesk(model: model, style: style, drawing: scripts)
}

/// What a formula says of each of some shapes: yes or no, nil for neither.
@MainActor
private func verdicts(_ formula: FormulaText, on shapes: [ShapeID], in editor: CanvasEditor) async throws -> [Bool?] {
    let formulas = try require(editor.formulas)
    var said: [Bool?] = []
    for shape in shapes {
        if case .value(.yes(let holds))? = await formulas.working(formula, on: shape)?.outcome { said.append(holds) } else { said.append(nil) }
    }
    return said
}

private struct RuleRun: Sendable {
    let id: String
    let category: String
    let passed: Bool
    let said: String
    let milliseconds: Int
}

@MainActor
private func run(_ one: RuleCase, style: AskStyle) async throws -> RuleRun {
    let recorder = RecordingModel(evaluatedModel(via: ProcessInfo.processInfo.environment["RULE_FORMULAS_VIA"]))
    let desk = try desk(for: one, model: recorder, style: style), editor = desk.editor
    defer { desk.close() }
    let type = try await desk.shape(titled: one.type), chips = try require(editor.ruleChips), writer = try require(editor.ruleFormulaWriter)
    var index: Int?
    if let had = one.had {
        editor.ruleWriter?.setRules([Rule(says: "Before.", formula: FormulaText(had))], of: type)
        index = 0
    }
    let start = ContinuousClock.now
    let box = RuleBox(type: type, index: index)
    chips.typed(one.says, in: box, stored: index.map { RuleBook.rules(of: type, in: editor)[$0] })
    chips.commit(box)
    for attempt in 0...apiRetries {
        while writer.isAsking { try? await Task.sleep(for: .milliseconds(20)) }
        guard recorder.calls.last.map(failedForTheAPI) == true else { break }
        guard attempt < apiRetries else { throw WordsDeskRefused(said: "\(one.id): the API failed it \(apiRetries) times") }
        // The rule as it was, written again.
        try? await Task.sleep(for: apiRetryWait * (1 << attempt))
        let was = RuleBook.rules(of: type, in: editor)[0]
        editor.ruleWriter?.setRules([Rule(says: "Before.", formula: was.formula)], of: type)
        chips.typed(one.says, in: RuleBox(type: type, index: 0), stored: RuleBook.rules(of: type, in: editor)[0])
        chips.commit(RuleBox(type: type, index: 0))
    }
    let elapsed = Int((ContinuousClock.now - start) / .milliseconds(1))
    let formula = RuleBook.rules(of: type, in: editor).first?.formula
    let answers = recorder.calls.compactMap { try? $0.get().text.replacingOccurrences(of: "\n", with: " ⏎ ") }.joined(separator: " then ")
    var passed = false
    if let reference = one.reference {
        if let formula {
            var shapes: [ShapeID] = []
            for title in one.on { shapes.append(try await desk.shape(titled: title)) }
            let wanted = try await verdicts(FormulaText(reference, order: .labelsFirst), on: shapes, in: editor)
            passed = try await verdicts(formula, on: shapes, in: editor) == wanted
        }
    } else {
        passed = formula == nil
    }
    return RuleRun(id: one.id, category: one.category, passed: passed, said: answers, milliseconds: elapsed)
}

@MainActor let ruleFormulasLiveTests = Suite("A rule's formula, live", [
    test("the cases: each board draws with its type, and each reference is a yes or no on every shape it names") {
        let cases = try ruleCases()
        expectEqual(Set(cases.map(\.id)).count, cases.count, "each case has an id of its own")
        expect(cases.filter { $0.reference == nil }.count >= 20, "twenty that have to be judged")
        for one in cases {
            let desk = try desk(for: one, model: ScriptedLanguageModel())
            defer { desk.close() }
            let type = try awaitResult { try await desk.shape(titled: one.type) }
            expect(desk.editor.types?.isType(type) == true, "\(one.id): \(one.type) is a type")
            let shapes = try one.on.map { title in try awaitResult { try await desk.shape(titled: title) } }
            for text in [one.reference, one.had].compactMap({ $0 }) {
                let formula = FormulaText(text, order: .labelsFirst)
                expectEqual(try require(desk.editor.formulas).problem(with: formula, for: FormulaNamesKey([type])), nil, "\(one.id): \(text) reads")
                let said = try awaitResult(timeout: 30) { try await verdicts(formula, on: shapes, in: desk.editor) }
                expect(!said.contains(nil), "\(one.id): \(text) is a yes or no on each: \(said)")
            }
        }
    },
    test("with RULE_FORMULAS_LIVE=1: each sentence typed in its type's Rules tab, scored by what its formula says, or by there being none") {
        let environment = ProcessInfo.processInfo.environment
        guard environment["RULE_FORMULAS_LIVE"] == "1" else { return }
        let way = environment["RULE_FORMULAS_VIA"]
        if let missing = missingModel(via: way) { return expect(false, missing) }
        let runs = max(Int(environment["RULE_FORMULAS_RUNS"] ?? "") ?? 3, 1)
        let only = environment["RULE_FORMULAS_CASES"].map { Set($0.components(separatedBy: ",")) }
        let cases = try ruleCases().filter { only?.contains($0.id) ?? true }
        let asked = (0..<runs).flatMap { _ in cases }
        print("── \(cases.count) cases × \(runs) runs on \(evaluatedName(.shipped, via: way))")
        var line = asked[...], done: [RuleRun] = []
        let workers = (0..<4).map { _ in
            Task { @MainActor in
                while let next = line.popFirst() { done.append(try await run(next, style: .shipped)) }
            }
        }
        try awaitResult(timeout: Double(asked.count) * 70 + 120) { for worker in workers { try await worker.value } }
        for one in cases {
            let own = done.filter { $0.id == one.id }
            print("\(one.id) \(one.category.padding(toLength: 7, withPad: " ", startingAt: 0)) \(own.filter(\.passed).count)/\(own.count)  “\(one.says)”")
            for failed in own where !failed.passed { print("     FAILED: \(failed.said)") }
        }
        for category in ["calc", "changed", "judged"] {
            let own = done.filter { $0.category == category }
            guard !own.isEmpty else { continue }
            print("── \(category): \(own.filter(\.passed).count) of \(own.count)")
        }
        print("── p50 \(percentile(done.map(\.milliseconds), 0.5)) ms, p90 \(percentile(done.map(\.milliseconds), 0.9)) ms")
        let judged = Set(cases.filter { $0.reference == nil }.map(\.id)), worked = done.filter { !judged.contains($0.id) }
        expectEqual(done.filter { judged.contains($0.id) && !$0.passed }.map(\.id), [], "rules that have to be judged, turned into a formula")
        expect(atLeast(90, worked.filter(\.passed).count, of: worked.count), "90% of the rules that need no judging: \(worked.filter(\.passed).count) of \(worked.count)")
    },
])
