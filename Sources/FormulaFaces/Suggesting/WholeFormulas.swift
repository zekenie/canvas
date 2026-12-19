import Formulas
import Foundation
import FuzzyMatching

// What a formula can start as before anyone knows the language: whole formulas in words, each worked out from the names a shape answers to
// and what stands in them (sums, averages, counts, the latest and the earliest of what its rows, its place and its arrows hold), in the
// order they are listed. Pure: given what a shape answers to; what each comes to is asked of the engine afterwards.

/// A formula in words.
struct Idea: Equatable {
    /// What the row says: `average of orders’ total`.
    var words: String
    var formula: String
    /// What a person may call it (`mean`, `biggest`): the words typed are matched against these and the row's own.
    var keys: String
    /// What a value made of it would be called.
    var name: String?
    /// It gives a color.
    var isColor = false

    /// The slot it has to fit, where that is settled.
    var fills: String? { isColor ? FormulaNames.colorSlot : nil }
}

/// What the ideas are made from.
struct IdeaInput {
    /// What the formula is for: a value's name (`""` for one that is not named yet), or the color.
    enum Fills: Equatable { case anything, number, day, yesNo, text, color }

    var fills: Fills
    /// A new value is being added: what it is called is not settled, and color is offered with the rest.
    var isFresh: Bool
    /// What the types say the shape has besides what the formula fills, and what the shape has already where a value is added.
    var own: [NamedValue]
    var has: [String]
    /// The formulas of its values, of which a new one needs no second.
    var formulas: [String]
    var rows: [NamedRow]
    var far: (NamedRow) -> NameSet
    /// What is inside it and what points at it, and what those hold that says a number.
    var inside: [String]
    var insideCount: Int
    var incoming: [String]
    var incomingCount: Int
    /// It is no plain note: a frame, a subboard.
    var isPlace: Bool
    var hasTypes: Bool
    var hasColorFormula: Bool
    /// The numbers its shapes' values come to, by each value's label: a color may be given by where most of them stand.
    var numbers: [String: [Double]]
    /// The colors a formula may give, by name.
    var colors: [String]
}

enum WholeFormulas {
    private static let means = [
        "avg": "average avg mean", "sum": "sum total add up altogether", "max": "largest biggest most highest greatest max maximum",
        "min": "smallest least lowest min minimum", "count": "how many count number", "latest": "latest last newest", "earliest": "earliest first oldest",
    ]

    static func make(_ input: IdeaInput) -> [Idea] {
        var out: [Idea] = []
        func add(_ words: String, _ formula: String, _ keys: String = "", _ name: String? = nil, isColor: Bool = false) {
            guard !out.contains(where: { $0.formula == formula }) else { return }
            out.append(Idea(words: words, formula: formula, keys: (words + " " + keys).lowercased(), name: name, isColor: isColor))
        }
        func said(_ label: String) -> String { FormulaText.saying(label) }
        func sayingStep(_ label: String) -> String { FormulaText.saying(label, afterDot: true) }
        let own = input.own
        switch input.fills {
        case .text: return []
        case .color:
            return colors(input)
        case .yesNo:
            for row in input.rows where row.isMany {
                let name = said(row.label)
                add("has any \(row.label)", "count(\(name)) > 0", "any some")
                for value in input.far(row).values where value.kind == .yesNo {
                    let flag = NameWords.Flag(value.label)
                    add("every one of its \(row.label) \(flag.is)", "all(\(name).\(sayingStep(value.label)))", "all")
                    add("any of its \(row.label) \(flag.is)", "any(\(name).\(sayingStep(value.label)))", "some one")
                }
            }
            for value in own where value.kind == .day { add("\(value.label) has passed", "\(said(value.label)) < today", "late overdue past") }
            return out
        case .anything, .number, .day: break
        }
        let isDay = input.fills == .day, kindIsKnown = input.fills != .anything
        let manyRows = input.rows.filter(\.isMany)
        // What is inside it and what points here: the values they hold by the names they go by.
        if !isDay {
            let lists: [(names: [String], word: String, count: Int, phrase: (String) -> String)] = [
                (input.inside, "inside", input.insideCount, { "\($0) inside" }), (input.incoming, "incoming", input.incomingCount, { "incoming \($0)" }),
            ]
            for (all, word, count, phrase) in lists where count > 0 {
                let names = Array(all.prefix(1))
                for n in names where !input.isFresh || !input.has.contains(where: { $0 == n }) {
                    add("sum of \(phrase(n))", "sum(\(word).\(sayingStep(n)))", means["sum"]! + " " + word, n)
                }
                add(word == "inside" ? "how many are inside" : "how many point here", "count(\(word))", means["count"]! + " " + word, "count")
                for n in names {
                    add("average \(phrase(n))", "avg(\(word).\(sayingStep(n)))", means["avg"]! + " " + word, "average \(n)")
                    add("largest \(phrase(n))", "max(\(word).\(sayingStep(n)))", means["max"]! + " " + word, "largest \(n)")
                }
            }
        }
        if input.isFresh, !isDay {
            for (worked, limit) in limits(input) {
                add("\(limit.label) minus \(worked.label)", "\(said(limit.label)) - \(said(worked.label))", "left remaining room less over difference", "left")
            }
        }
        for row in manyRows {
            let path = said(row.label), its = NameWords.possessive(row.label), one = NameWords.one(of: row.label)
            let far = input.far(row).values
            if !isDay {
                for value in far where value.kind == .number {
                    for (function, word) in [("avg", "average"), ("sum", "sum"), ("max", "largest"), ("min", "smallest")] {
                        add("\(word) of \(its) \(value.label)", "\(function)(\(path).\(sayingStep(value.label)))", means[function]!, function == "sum" ? value.label : "\(word) \(one)")
                    }
                }
            }
            if isDay || !kindIsKnown {
                for value in far where value.kind == .day {
                    add("latest of \(its) \(value.label)", "max(\(path).\(sayingStep(value.label)))", means["latest"]!, "last \(value.label)")
                    add("earliest of \(its) \(value.label)", "min(\(path).\(sayingStep(value.label)))", means["earliest"]!, "first \(value.label)")
                }
            }
            if !isDay {
                add("how many \(row.label)", "count(\(path))", means["count"]!, "\(row.label) count")
                for value in far where value.kind == .yesNo {
                    let flag = NameWords.Flag(value.label), tick = said(value.label)
                    add("how many \(row.label) \(flag.are)", "count(\(path)[\(tick)])", means["count"]!, value.label)
                    add("how many \(row.label) \(flag.arent)", "count(\(path)[not \(tick)])", means["count"]! + " un\(value.label) not", flag.opposite)
                    for number in far where number.kind == .number {
                        let what = number.label
                        for (function, word) in [("sum", "sum"), ("avg", "average")] {
                            let name = function == "sum" ? what : "average \(one)"
                            add(flag.before.map { "\(word) of \($0) \(its) \(what)" } ?? "\(word) of \(its) \(what) that \(flag.are)",
                                "\(function)(\(path)[\(tick)].\(sayingStep(what)))", means[function]!, flag.before.map { function == "sum" ? "\($0) \(what)" : "average \($0) \(one)" } ?? "\(name) \(value.label)")
                            add(flag.beforeNot.map { "\(word) of \($0) \(its) \(what)" } ?? "\(word) of \(its) \(what) that \(flag.arent)",
                                "\(function)(\(path)[not \(tick)].\(sayingStep(what)))", means[function]! + " un\(value.label) not aren’t",
                                flag.beforeNot.map { function == "sum" ? "\($0) \(what)" : "average \($0) \(one)" } ?? "\(name) \(flag.opposite)")
                        }
                    }
                }
            }
        }
        guard input.isFresh else { return out }
        // What a value of the shape is already is no new one; the order below is of what is left.
        let kept = Set(input.formulas.map(spelled))
        out = out.filter { !kept.contains(spelled($0.formula)) }
        if input.hasTypes, !input.hasColorFormula {
            // What it holds first, then what is left of its limit, then a color, then the rest.
            let left = out.filter { $0.name == "left" }, had = out.filter { $0.name != "left" }, given = colors(input).filter { !kept.contains(spelled($0.formula)) }
            let shown = left.isEmpty ? given.count : 1
            out = had.prefix(2) + left + given.prefix(shown) + had.dropFirst(2).prefix(1) + given.dropFirst(shown) + had.dropFirst(3)
        }
        return out
    }

    /// A formula as two ways of writing one are the same.
    private static func spelled(_ formula: String) -> String { formula.lowercased().filter { !$0.isWhitespace } }

    /// What a place comes to by a formula, and each number it has that is typed, which that may be held against.
    private static func limits(_ input: IdeaInput) -> [(worked: NamedValue, limit: NamedValue)] {
        guard input.isPlace else { return [] }
        let numbers = input.own.filter { $0.kind == .number }
        return numbers.filter(\.hasFormula).flatMap { worked in numbers.filter { !$0.hasFormula }.map { (worked, $0) } }
    }

    private static func colors(_ input: IdeaInput) -> [Idea] {
        var out: [Idea] = []
        func add(_ words: String, _ formula: String, _ keys: String) {
            out.append(Idea(words: words, formula: formula, keys: (words + " " + keys).lowercased(), name: "color", isColor: true))
        }
        func said(_ label: String) -> String { FormulaText.saying(label) }
        func has(_ color: String) -> Bool { input.colors.contains(color) }
        let own = input.own, dates = own.filter { $0.kind == .day }, ticks = own.filter { $0.kind == .yesNo }, numbers = own.filter { $0.kind == .number }
        if has("red") {
            for due in dates {
                for tick in ticks {
                    add("red once \(due.label) has passed and it \(NameWords.Flag(tick.label).isnt)", "if(\(said(due.label)) < today and not \(said(tick.label)), 'red')", "late overdue color")
                }
                add("red once \(due.label) has passed", "if(\(said(due.label)) < today, 'red')", "late overdue color")
            }
        }
        for (worked, limit) in limits(input) {
            for color in ["orange", "red"] where has(color) {
                add("\(color) once \(worked.label) \(worked.label.hasSuffix("s") ? "reach" : "reaches") \(limit.label)", "if(\(said(worked.label)) >= \(said(limit.label)), '\(color)')", "when if full over limit color")
            }
        }
        if has("green") {
            for tick in ticks { add("green when \(NameWords.Flag(tick.label).when)", "if(\(said(tick.label)), 'green')", "color") }
            // Over the middle one of them, in round figures, so it says something of some and not of all.
            for number in numbers {
                let all = (input.numbers[number.label] ?? []).sorted()
                guard all.count > 1, let first = all.first, let last = all.last, first < last else { continue }
                let middle = (first + last) / 2, ten = pow(10, floor(log10(max(1, middle)))), at = (middle / ten).rounded() * ten
                let shown = FormulaValue.shown(number: at)
                add("green when \(number.label) is over \(shown)", "if(\(said(number.label)) > \(shown), 'green')", "big high more color")
            }
        }
        if has("red") {
            for row in input.rows where row.isMany { add("red when it has no \(row.label)", "if(count(\(said(row.label))) = 0, 'red')", "none empty color") }
        }
        return out
    }

    /// Whether every word typed is one of the idea's, or the start of one.
    static func fits(_ idea: Idea, _ typed: String) -> Bool {
        let have = SuggestionReading.words(in: idea.keys)
        return SuggestionReading.words(in: typed).filter { !quiet.contains($0) }.allSatisfy { word in have.contains { $0.hasPrefix(word) } }
    }

    /// The same with a typo forgiven in each word that has the letters for one (`bigest cost`).
    static func isNear(_ idea: Idea, _ typed: String) -> Bool {
        let typed = SuggestionReading.words(in: typed).filter { !quiet.contains($0) }
        guard typed.contains(where: { $0.count >= FuzzyRanking.typoMinimumQuery }) else { return false }
        let have = FuzzyMatcher.Label(idea.keys)
        return typed.allSatisfy { word in
            FuzzyMatcher.match(FuzzyMatcher.Query(word), in: have, allowSubsequence: false).map { $0.score != FuzzyRanking.substring } ?? false
        }
    }

    private static let quiet: Set<String> = Set("a an the of its it is are all for their by per to and with in on each every this that s".split(separator: " ").map(String.init))
}
