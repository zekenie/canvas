import Canvas
import CanvasRPC
import CanvasTesting
import DecisionModels
import Formulas
import Foundation
import LanguageRules
import TestKit
import Titles
import Types
import Validation

// Rules of both kinds on cars changed at random: after each change what every car is warned of, what its rules say of it, what each rule
// counts and what the model was shown are held to what is read off the file by hand (`Lot.verdict`), with none of the checks' code nor the
// engine's.

/// How far the changes go: two hundred in the tests, as many as asked by hand (`RULE_CHANGES=2000 RULE_SEED=7`).
private let changes = ProcessInfo.processInfo.environment["RULE_CHANGES"].flatMap(Int.init) ?? 200
private let seed = ProcessInfo.processInfo.environment["RULE_SEED"].flatMap(UInt64.init) ?? 1

private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// What a judged rule says, and whether it is broken by a car as a model is shown it: its title and its values.
@MainActor private let judged: [(says: String, breaks: (String, JSONValue?) -> Bool)] = [
    ("Its name is short.", { title, _ in title.count > 6 }),
    ("The miles are believable.", { _, values in values?["miles"]?.numberValue.map { $0 > 60 } ?? false }),
    ("Its age suits it.", { _, values in values?["age"]?.numberValue.map { $0 > 40 } ?? false }),
]

/// The formulas rules here are given, each worked out by hand.
private enum Checked: Equatable {
    case aged(Double), under(Double), hasYear, milesAtLeastYear, notAfter, young, number
    case misspelled

    var text: String {
        switch self {
        case .aged(let years): "year(today) - year >= \(Int(years))"
        case .under(let miles): "miles < \(Int(miles))"
        case .hasYear: "year != blank"
        case .milesAtLeastYear: "miles * 30 >= year"
        case .notAfter: "year <= {\"The Pony\"}.year"
        case .young: "age < 45"
        case .number: "year"
        case .misspelled: "yaer > 3"
        }
    }

    static let all: [Checked] = [.aged(25), .aged(40), .under(50), .under(80), .hasYear, .milesAtLeastYear, .notAfter, .young, .number, .misspelled]
    static func reading(_ text: String) -> Checked? { all.first { $0.text == text } }
}

/// Forty cars of three types: Vintage, Convertible (built on Vintage or not) and Boat.
@MainActor
private final class Lot {
    let vintage = ShapeID(), convertible = ShapeID(), boat = ShapeID(), pony = ShapeID()
    var types: [ShapeID] { [vintage, convertible, boat] }
    let scene: RuleScene
    let decisions = ScriptedDecisionModel()
    var random: Seeded
    var editor: CanvasEditor { scene.editor }
    var cars: [AnyShapeRecord] { editor.document.shapes.filter { $0[TypeSchemaProperty.self] == nil } }

    init(seed: UInt64) throws {
        random = Seeded(state: seed)
        var shapes: [AnyShapeRecord] = []
        let first: [[Rule]] = [
            [Rule(says: judged[0].says), Rule(says: "Old.", formula: FormulaText(Checked.aged(25).text)), Rule(says: "Little used.", formula: FormulaText(Checked.under(80).text))],
            [Rule(says: judged[1].says), Rule(says: "", formula: FormulaText(Checked.milesAtLeastYear.text)), Rule(says: judged[2].says)],
            [Rule(says: "Old.", formula: FormulaText(Checked.aged(40).text))],
        ]
        for (i, id) in [vintage, convertible, boat].enumerated() {
            var type = typeCard(["Vintage", "Convertible", "Boat"][i], builds: i == 1 ? [vintage] : [], id: id)
            type[TypeSchemaProperty.self] = SchemaText(Self.schema(first[i]))
            shapes.append(type)
        }
        for i in 0..<40 {
            var car = card(i == 0 ? "The Pony" : i.isMultiple(of: 3) ? "Car \(i)" : "Roadster \(i)", of: [[vintage], [convertible], [boat], [boat, convertible]][i % 4], id: i == 0 ? pony : ShapeID())
            car[FieldValuesProperty.self] = FieldValues(["year": .number(Double(1960 + (i * 7) % 60)), "miles": .number(Double((i * 13) % 100))])
            shapes.append(car)
        }
        let judging = judged
        decisions.fallback = { request in
            let title = request.state["shape"]?["title"]?.stringValue ?? "", values = request.state["shape"]?["values"]
            let lines = (request.preface ?? "").split(separator: "\n").dropFirst()
            let broken = lines.map { line in judging.first { line.contains("\"\($0.says)\"") }?.breaks(title, values) ?? false }
            var yes = ["all": broken.contains(true) ? 0.05 : 0.95]
            for (i, breaks) in broken.enumerated() { yes["r\(i)"] = breaks ? 0.95 - Double(i) / 100 : 0.05 }
            return .success(DecisionAnswers(model: "scripted", yes: yes))
        }
        scene = try RuleScene(shapes, decisions: decisions)
        scene.settle()
    }

    static func schema(_ rules: [Rule]) -> String {
        #"{"type": "object", "properties": {"$rules": {"const": \#(RuleBook.literal(rules))}, "year": {"type": "number"}, "miles": {"type": "number"}, "#
            + #""age": {"type": "number", "x-canvas-formula": "year(today) - year"}}}"#
    }

    // MARK: By hand

    private func value(_ key: String, of car: AnyShapeRecord) -> Double? { car[FieldValuesProperty.self]?.values[key]?.numberValue }

    /// Every rule of a car, from the types its file says it is of.
    func rules(of car: AnyShapeRecord) -> [(type: ShapeID, rule: Rule)] {
        var held = Set((car[IsAProperty.self] ?? []).map(\.shape))
        if held.contains(convertible), (editor.shape(inFile: convertible)?[IsAProperty.self] ?? []).contains(where: { $0.shape == vintage }) { held.insert(vintage) }
        return types.filter { held.contains($0) && editor.shape(inFile: $0) != nil }.flatMap { type in RuleBook.rules(of: type, in: editor).map { (type, $0) } }
    }

    private func works(_ formula: Checked, on car: AnyShapeRecord) -> Bool? {
        let year = value("year", of: car), miles = value("miles", of: car)
        switch formula {
        case .aged(let years): return year.map { 2026 - $0 >= years }
        case .under(let most): return miles.map { $0 < most }
        case .hasYear: return year != nil
        case .milesAtLeastYear: return year.flatMap { year in miles.map { $0 * 30 >= year } }
        // What it names by its title and is there no more is the type's slip, and checks nothing.
        case .notAfter:
            guard let pony = editor.shape(inFile: pony), let than = value("year", of: pony) else { return nil }
            return year.map { $0 <= than }
        case .young: return year.map { 2026 - $0 < 45 }
        case .number, .misspelled: return nil
        }
    }

    enum Verdict: String { case flags, holds, blank, ignored }

    func verdict(_ rule: Rule, on car: AnyShapeRecord) throws -> Verdict? {
        if let formula = rule.formula {
            if car[IgnoredRulesProperty.self]?.contains(rule.key) == true { return .ignored }
            let formula = try require(Checked.reading(formula.text), formula.text)
            return works(formula, on: car).map { $0 ? .holds : .flags } ?? .blank
        }
        guard !rule.says.isEmpty else { return nil }
        if car[IgnoredRulesProperty.self]?.contains(rule.key) == true { return .ignored }
        // One the scripted model knows nothing of is met.
        guard let says = judged.first(where: { $0.says == rule.says }) else { return .holds }
        var values: JSONObject = [:]
        for key in ["year", "miles"] { values[key] = value(key, of: car).map { .number($0) } }
        values["age"] = value("year", of: car).map { .number(2026 - $0) }
        return says.breaks(car[TitleProperty.self] ?? "", .object(values)) ? .flags : .holds
    }

    private func said(_ state: RuleState) -> String {
        switch state {
        case .flags: "flags"
        case .holds: "holds"
        case .ignored: "ignored"
        case .unanswered: "blank"
        case .unsure: "unsure"
        case .checking: "checking"
        }
    }

    /// Stops at the first thing that isn't as it should be: what comes after it is from the same.
    private func hold<T: Equatable>(_ said: T, to wanted: T, _ name: String) throws {
        _ = try require(said == wanted ? true : nil, "\(name): \(said), not \(wanted)")
    }

    /// Holds everything that is said of the rules to what the file says by hand.
    func check(_ what: String) throws {
        var flagged: [RuleKey: Set<ShapeID>] = [:]
        for car in cars {
            let name = "\(what): \(car[TitleProperty.self] ?? "")"
            var states: [String] = [], warnings: [String] = []
            for (type, rule) in rules(of: car) {
                guard let verdict = try verdict(rule, on: car) else { continue }
                states.append("\(editor.ruleWords(rule, of: type)) \(verdict.rawValue)")
                if verdict == .flags {
                    warnings.append(editor.ruleWords(rule, of: type))
                    flagged[RuleKey(type: type, says: rule.key), default: []].insert(car.id)
                }
            }
            let standings = scene.checks.verdicts(of: car).map { "\(editor.ruleWords($0.rule.rule, of: $0.rule.type)) \(said($0.state))" }
            try hold(standings.sorted(), to: states.sorted(), name)
            try hold(scene.warnings(of: car.id).sorted(), to: warnings.sorted(), name)
        }
        for type in types where editor.shape(inFile: type) != nil {
            for rule in RuleBook.rules(of: type, in: editor) {
                let key = RuleKey(type: type, says: rule.key)
                try hold(scene.checks.flagged(by: key), to: flagged[key] ?? [], "\(what): what “\(rule.key)” flags")
            }
        }
    }

    // MARK: At random

    /// Something changed, and what.
    func change() -> String {
        let car = cars.randomElement(using: &random)
        switch Int.random(in: 0..<20, using: &random) {
        case 0..<6:
            guard let car else { return "nothing" }
            let key = ["year", "miles"].randomElement(using: &random)!
            let number = Double(Int.random(in: key == "year" ? 1950...2025 : 0...100, using: &random))
            let values: [JSONValue?] = [nil, .string("soon"), .number(number), .number(number), .number(number)]
            let value = values[Int.random(in: values.indices, using: &random)]
            editor.transact("Change Value") { $0.update(inFile: car.id) { record in
                var values = record[FieldValuesProperty.self]?.values ?? [:]
                values[key] = value
                record[FieldValuesProperty.self] = values.isEmpty ? nil : FieldValues(values)
            } }
            return "\(car[TitleProperty.self] ?? "")’s \(key) is \(value?.compactText ?? "nothing")"
        case 6..<12:
            let type = types.randomElement(using: &random)!
            guard editor.shape(inFile: type) != nil else { return "nothing" }
            var rules = RuleBook.rules(of: type, in: editor)
            let what = changeOne(&rules)
            editor.ruleWriter?.setRules(rules, of: type)
            return what
        case 12, 13:
            guard let car else { return "nothing" }
            let of = types.filter { _ in Bool.random(using: &random) }
            editor.transact("Change Types") { $0.update(inFile: car.id) { $0[IsAProperty.self] = of.isEmpty ? nil : of.map(TypeLink.init) } }
            return "\(car[TitleProperty.self] ?? "") is of \(of.count) types"
        case 14:
            guard let held = editor.shape(inFile: convertible) else { return "nothing" }
            let builds = held[IsAProperty.self] != nil
            editor.transact("Change Type") { $0.update(inFile: self.convertible) { $0[IsAProperty.self] = builds ? nil : [TypeLink(self.vintage)] } }
            return "Convertible builds on \(builds ? "nothing" : "Vintage")"
        case 15, 16:
            guard let car, let rule = rules(of: car).randomElement(using: &random) else { return "nothing" }
            let ignored = car[IgnoredRulesProperty.self]?.contains(rule.rule.key) == true
            if ignored { editor.ruleWriter?.stopIgnoring(rule.rule.key, on: car.id) } else { editor.ruleWriter?.ignore(rule.rule.key, on: car.id) }
            return "\(car[TitleProperty.self] ?? "") \(ignored ? "stops ignoring" : "ignores") “\(rule.rule.key)”"
        case 17:
            guard let gone = Bool.random(using: &random) ? car?.id : ([pony] + types).randomElement(using: &random), editor.document[gone] != nil else { return "nothing" }
            editor.transact("Delete") { $0.delete([gone]) }
            return "\(types.contains(gone) ? "a type" : "a car") deleted"
        default:
            for _ in 0...Int.random(in: 0..<3, using: &random) { editor.undo() }
            if Bool.random(using: &random) { editor.redo() }
            return "undone"
        }
    }

    private func changeOne(_ rules: inout [Rule]) -> String {
        let formula = FormulaText(Checked.all.randomElement(using: &random)!.text)
        let at = rules.indices.randomElement(using: &random)
        switch (Int.random(in: 0..<7, using: &random), at) {
        case (0, let at?):
            rules.remove(at: at)
            return "a rule taken away"
        case (1, let at?):
            rules[at].formula = rules[at].formula == nil ? formula : nil
            return "a rule \(rules[at].formula?.text ?? "judged")"
        case (2, let at?) where rules[at].formula != nil:
            rules[at].formula = formula
            return "a rule is now \(formula.text)"
        case (3, let at?) where rules[at].formula != nil:
            rules[at].says = ["Old.", "Young.", "", judged[0].says].randomElement(using: &random)!
            return "a rule says “\(rules[at].says)”"
        case (4, _):
            rules.shuffle(using: &random)
            return "rules in another order"
        case (5, let at?):
            rules[at].draft = rules[at].draft == nil ? "year >" : nil
            return "a draft begun or gone"
        default:
            let says = (judged.map(\.says) + ["", "Old.", "Young.", "Fine."]).randomElement(using: &random)!
            rules.append(judged.contains { $0.says == says } && Bool.random(using: &random) ? Rule(says: says) : Rule(says: says, formula: formula))
            return "a rule “\(says)” \(formula.text) added"
        }
    }
}

@MainActor let ruleWanderingTests = Suite("Rules, wandering", [
    test("after each of many changes to cars, rules and types, every verdict, warning and count is what the file says by hand") {
        for start in seed..<seed + 2 {
            let lot = try Lot(seed: start)
            try lot.check("at first")
            for i in 0..<changes / 2 {
                var what: [String] = []
                for _ in 0...Int.random(in: 0..<3, using: &lot.random) { what.append(lot.change()) }
                lot.scene.settle()
                try lot.check("\(start).\(i) \(what.joined(separator: ", "))")
            }
        }
    },
])
