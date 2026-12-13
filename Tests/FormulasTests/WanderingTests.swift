import Canvas
import CanvasTesting
import Formulas
import Foundation
import TestKit

// The answers held over files changed at random (`Wanderer`): to what the file says (`PlainAnswers`), to what was told of them, to
// their workings, and to what an editor says in which nothing lands later.

/// How far the random changes go: a few hundred in the tests, as many as asked by hand (`FORMULA_CHANGES=20000`).
private let changes = ProcessInfo.processInfo.environment["FORMULA_CHANGES"].flatMap(Int.init) ?? 400
private let firstSeed = ProcessInfo.processInfo.environment["FORMULA_SEED"].flatMap(UInt64.init) ?? 1

/// Changes a file at random and checks every answer after each few changes. What sorts of answers there were, and how many of each.
@MainActor private func wander(seed: UInt64, changes: Int, every: Int, cutting: Bool) throws -> [String: Int] {
    var met: [String: Int] = [:]
    let clock = Clock(), h = try shop(today: { clock.day }), mirror = Mirror(h)
    var wanderer = Wanderer(h, clock: clock, seed: seed), cuts = SplitMix64(state: seed &* 31)
    if cutting { h.formulas.cutsRuns = { cuts.next() % 3 == 0 ? nil : Int(cuts.next() % 60) } }
    for step in 1 ... changes {
        wanderer.change()
        // A run that is away may come home between two changes as well as after them.
        if cutting, cuts.next() % 3 == 0 { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.001)) }
        guard step % every == 0 else { continue }
        h.settleFormulas()
        let plain = PlainAnswers(h.editor, today: clock.day)
        var wrong = plain.check() + mirror.missed(h)
        met.merge(plain.met, uniquingKeysWith: +)
        if wrong.isEmpty, step % (every * 8) == 0 { wrong = try apart(h, clock, from: wanderer.random) }
        guard wrong.isEmpty else {
            expect(false, "seed \(seed), change \(step), \(wanderer.last):\n    \(wrong.prefix(4).joined(separator: "\n    "))")
            break
        }
    }
    return met
}

/// Where the workings of some of the file's answers come to something else than they do, or an editor in which nothing lands later
/// says something else of any.
@MainActor private func apart(_ h: EditorHarness, _ clock: Clock, from random: SplitMix64) throws -> [String] {
    let picture = try still(h, today: { clock.day }), formulas = try require(picture.formulas)
    var random = random, wrong: [String] = [], shown: [(shape: ShapeID, slot: String)] = []
    // Asked in any order.
    for record in Goods.records(in: h.editor).sorted(by: { _, _ in random.next() % 2 == 0 }) {
        let answers = h.formulas.answers(of: record.id), there = formulas.answers(of: record.id)
        if there != answers { wrong.append("#\(record.id.rawValue.uuidString.suffix(3)) is \(there) where nothing lands later, and \(answers) here") }
        shown += answers.keys.sorted().map { (record.id, $0) }
    }
    for type in Goods.types(in: h.editor) {
        for field in type[Recipes.self]?.fields ?? [] {
            let here = h.formulas.problem(ofGiver: type.id, field.key), there = formulas.problem(ofGiver: type.id, field.key)
            // Every shape has been asked, so one that only working it out on them finds has been found there too.
            if there != here {
                wrong.append("\(field.key) of #\(type.id.rawValue.uuidString.suffix(3)) has the slip \(there?.line ?? "none") where nothing lands later, and \(here?.line ?? "none") here")
            }
        }
    }
    for _ in 0 ..< min(6, shown.count) {
        let one = shown[Int(random.next() % UInt64(shown.count))], answer = h.formulas.answer(of: one.shape, one.slot)
        let working = try h.working(of: one.shape, one.slot)
        // A slip of a type's formula is told as that of the formula, and as a wait for the type on each of its shapes.
        if case .giver(let type)? = answer?.source, let slip = working?.problem, [.slip, .unfinished].contains(slip.kind) {
            if answer?.problem?.kind != .waits || answer?.problem?.shapes != [type] { wrong.append("\(one.slot) has the slip \(slip.line), and \(answer?.problem?.line ?? "none") on its shapes") }
            continue
        }
        // A problem may offer more to whoever rests on it.
        func said(_ outcome: FormulaAnswer.Outcome?) -> [String] {
            switch outcome {
            case .value(let value)?: ["\(value)"]
            case .problem(let problem)?: ["\(problem.kind)", problem.short, "\(problem.shapes)"]
            case nil: []
            }
        }
        if said(working?.outcome) != said(answer?.outcome) {
            let record = h.editor.shape(inFile: one.shape), names = record.flatMap(Goods.key).flatMap { h.formulas.names(for: $0) }
            let own = record?[FormulasProperty.self]?[one.slot]?.formula, text = own ?? names?.values.first { $0.key == one.slot }?.formula ?? names?.targets[one.slot]?.formula
            wrong.append("#\(one.shape.rawValue.uuidString.suffix(3)) \(one.slot) = \(text?.text ?? "nothing") is \(said(answer?.outcome)), and worked out to be shown \(said(working?.outcome))")
        }
    }
    return wrong
}

/// Holds that answers of every sort were checked (but from a seed that was asked for, whose changes may make none of one), and
/// prints how many of each when asked how far to go.
@MainActor private func expectAll(_ met: [String: Int], file: StaticString = #fileID, line: UInt = #line) {
    if ProcessInfo.processInfo.environment["FORMULA_CHANGES"] != nil { print("checked:", met.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")) }
    guard ProcessInfo.processInfo.environment["FORMULA_SEED"] == nil else { return }
    for sort in ["value", "blank", "loop", "waits", "slip", "unfinished", "unfit"] { expect(met[sort, default: 0] > 0, "no answer was \(sort)", file: file, line: line) }
}

@MainActor let wanderingTests = Suite("Kept answers, wandering", [
    test("after each of many changes made at random, every answer is what the file says") {
        var met: [String: Int] = [:]
        for seed in firstSeed ..< firstSeed + 4 { met.merge(try wander(seed: seed, changes: changes / 4, every: 1, cutting: false), uniquingKeysWith: +) }
        expectAll(met)
    },
    test("and after several at a time, with the runs cut short anywhere") {
        var met: [String: Int] = [:]
        for seed in firstSeed + 100 ..< firstSeed + 104 { met.merge(try wander(seed: seed, changes: changes / 2, every: 5, cutting: true), uniquingKeysWith: +) }
        expectAll(met)
    },
])
