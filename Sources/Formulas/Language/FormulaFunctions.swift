import Canvas

// The functions a formula may call: a table, each with the least and most it takes, what it says when given another number, a line
// on what it gives, and what other programs call it. The table is a point (`FormulaFunctions`) the plugin fills with the functions
// of the language, and any plugin may add one that takes values and gives a value; the evaluator takes the table as a value.

/// What another program calls a function.
public struct FormulaAlias: Hashable, Sendable {
    public let name: String
    /// What to do here, in words, where the function's own name in its place would not do it; nil where it would.
    public let advice: String?

    public init(_ name: String, advice: String? = nil) {
        self.name = name
        self.advice = advice
    }
}

/// A function of the language: its name, how many things it takes, and what it gives.
public struct FormulaFunction: Sendable {
    /// In lower case: any case is read.
    public let name: String
    public let least: Int
    /// Nil for any number.
    public let most: Int?
    /// What is said when it is given another number of things; nil for the usual words.
    public let takes: String?
    /// One line on what it gives.
    public let gives: String
    /// The other names spreadsheets use for it.
    public let aliases: [FormulaAlias]
    let implementation: Implementation

    enum Implementation: Sendable {
        case builtIn(FormulaBuiltIn)
        case values(@Sendable ([[FormulaValue]]) throws(FormulaProblem) -> FormulaValue)
    }

    /// A function of values: one list of the values each thing it is given comes to (blanks left out, shapes never among them).
    /// A problem it throws is the formula's, said where the call is.
    public init(name: String, least: Int, most: Int?, takes: String? = nil, gives: String, aliases: [FormulaAlias] = [],
                apply: @escaping @Sendable ([[FormulaValue]]) throws(FormulaProblem) -> FormulaValue) {
        self.init(name: name, least: least, most: most, takes: takes, gives: gives, aliases: aliases, implementation: .values(apply))
    }

    init(name: String, least: Int, most: Int?, takes: String? = nil, gives: String, aliases: [FormulaAlias] = [], implementation: Implementation) {
        self.name = name.lowercased()
        self.least = least
        self.most = most
        self.takes = takes
        self.gives = gives
        self.aliases = aliases
        self.implementation = implementation
    }

    /// What is said of a call with the wrong number of things.
    var arityMessage: String {
        takes ?? "\(name) takes \(most == 1 ? "one value" : "a list, or several values")."
    }
}

/// The functions of the language that are worked out by the evaluator itself.
enum FormulaBuiltIn: Sendable {
    case sum, avg, min, max, count, any, all, first, last, sort, unique, take, join, contains, `if`, round, abs, date, year, month, day
}

/// The functions a formula may call, by name.
public struct FormulaFunctionTable: Sendable {
    public let functions: [FormulaFunction]
    private let byName: [String: Int]
    private let byAlias: [String: (function: Int, advice: String?)]

    /// A name given twice is the later function's.
    public init(_ functions: [FormulaFunction]) {
        var kept: [FormulaFunction] = [], byName: [String: Int] = [:], byAlias: [String: (function: Int, advice: String?)] = [:]
        for function in functions {
            if let index = byName[function.name] {
                kept[index] = function
            } else {
                byName[function.name] = kept.count
                kept.append(function)
            }
        }
        for (index, function) in kept.enumerated() {
            for alias in function.aliases where byName[alias.name.lowercased()] == nil {
                byAlias[alias.name.lowercased()] = (index, alias.advice)
            }
        }
        self.functions = kept
        self.byName = byName
        self.byAlias = byAlias
    }

    /// The functions of the language and no others.
    public static let standard = FormulaFunctionTable(FormulaFunctionTable.language)

    /// The functions the plugins put in the point, in plugin order.
    @MainActor
    public init(registry: Registry) {
        self.init(registry.contributions(to: FormulaFunctions.self).map(\.value))
    }

    public func function(named name: String) -> FormulaFunction? {
        byName[name.lowercased()].map { functions[$0] }
    }

    /// What is said of a function that is not here: what a spreadsheet calls another, or the nearest name.
    func unknown(_ name: String, written: String, range: Range<Int>) -> FormulaProblem {
        let word = name.lowercased()
        var hint: String?, advice: String?
        if let alias = byAlias[word] {
            advice = alias.advice
            if advice == nil { hint = functions[alias.function].name }
        } else if let other = Self.notFunctions[word] {
            (hint, advice) = other
        } else {
            hint = FormulaSuggestion.nearest(to: word, among: functions.map(\.name))
        }
        return FormulaProblem(.slip, short: "doesn’t read", message: "There is no “\(written)”.", hint: hint, range: range, advice: advice)
    }

    /// Names other programs have that no function here stands for, and what is written in its place or done instead (nothing, where
    /// nothing does it).
    private static let notFunctions: [String: (hint: String?, advice: String?)] = {
        let joins = "& joins words: a & b", leads = "a row’s name leads to the other shape: placed by.region"
        return ["concat": (nil, joins), "concatenate": (nil, joins), "now": (FormulaWord.today.rawValue, nil), "len": (nil, nil),
                "lookup": (nil, leads), "vlookup": (nil, leads), "hlookup": (nil, leads), "xlookup": (nil, leads)]
    }()

    private static var language: [FormulaFunction] {
        func make(_ name: String, _ least: Int, _ most: Int?, takes: String? = nil, _ built: FormulaBuiltIn, gives: String, aliases: [FormulaAlias] = []) -> FormulaFunction {
            FormulaFunction(name: name, least: least, most: most, takes: takes, gives: gives, aliases: aliases, implementation: .builtIn(built))
        }
        func tested(_ names: String..., by example: String) -> [FormulaAlias] { names.map { FormulaAlias($0, advice: "put the test in brackets: \(example)") } }
        let first = "first(a, b) is the first that isn’t blank"
        return [
            make("sum", 1, nil, .sum, gives: "the total of its numbers; 0 for none",
                 aliases: [FormulaAlias("total")] + tested("sumif", "sumifs", by: "sum(orders[paid].total)")),
            make("avg", 1, nil, .avg, gives: "the mean of its numbers; blank for none",
                 aliases: [FormulaAlias("average"), FormulaAlias("mean")] + tested("averageif", "averageifs", by: "avg(orders[paid].total)")),
            make("min", 1, nil, .min, gives: "the least of its numbers or days; blank for none", aliases: [FormulaAlias("smallest")]),
            make("max", 1, nil, .max, gives: "the greatest of its numbers or days; blank for none", aliases: [FormulaAlias("largest")]),
            make("count", 1, nil, .count, gives: "how many values it has, blanks left out",
                 aliases: tested("countif", "countifs", by: "count(orders[paid])")),
            make("any", 1, nil, .any, gives: "yes when one of its values is yes; no for none"),
            make("all", 1, nil, .all, gives: "yes when every one of its values is yes; blank for none"),
            make("first", 1, nil, .first, gives: "the first value that isn’t blank",
                 aliases: [FormulaAlias("iferror", advice: first), FormulaAlias("ifblank", advice: first), FormulaAlias("coalesce", advice: first)]),
            make("last", 1, nil, .last, gives: "the last value that isn’t blank"),
            make("sort", 1, 2, takes: "sort takes a list and what to sort it by.", .sort, gives: "its list, least first, by what is worked out for each"),
            make("unique", 1, nil, .unique, gives: "each of its values once", aliases: [FormulaAlias("distinct")]),
            make("take", 2, 2, takes: "take takes a list and how many.", .take, gives: "the first of its list, as many as said"),
            make("join", 1, nil, .join, gives: "its values as words in one, with the last thing between them", aliases: [FormulaAlias("textjoin")]),
            make("contains", 2, 2, takes: "contains takes a list or a text, and what to look for.", .contains, gives: "yes when the list has the item or the text has the part"),
            make("if", 2, 3, takes: "if takes a test and one or two values.", .if, gives: "the first value when the test holds, else the second or blank"),
            make("round", 1, 2, takes: "round takes a number and how many places.", .round, gives: "a number to some places, none by default"),
            make("abs", 1, 1, .abs, gives: "a number without its sign"),
            make("date", 3, 3, takes: "date takes a year, a month and a day.", .date, gives: "the day of a year, a month and a day of the month", aliases: [FormulaAlias("datevalue")]),
            make("year", 1, 1, .year, gives: "the year of a day"),
            make("month", 1, 1, .month, gives: "the month of a day, 1 to 12"),
            make("day", 1, 1, .day, gives: "the day of the month of a day"),
        ]
    }
}

/// The functions a formula may call (`FormulaFunction`): the plugin of the language gives those of the language, and a plugin may
/// give another that takes values and gives a value. One for each name.
public enum FormulaFunctions {}

extension FormulaFunctions: KeyedExtensionPoint {
    public typealias Contribution = FormulaFunction
    public static var owner: PluginID { .formulas }
    public static func uniqueKeys(of function: FormulaFunction, for _: ShapeTarget) -> [AnyHashable] { [function.name] }
    public static func summary(of function: FormulaFunction, for _: ShapeTarget) -> String { "formula function \(function.name)" }

    /// A name a formula can write, and a count of arguments that can be given.
    public static func check(_ registry: Registry) throws(RegistryError) {
        let functions = registry.contributions(to: FormulaFunctions.self).map(\.value)
        for function in functions {
            guard function.name.first.map({ $0.isLetter || $0 == "_" }) == true, function.name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }),
                  !FormulaWords.joiners.contains(function.name), function.name != FormulaWord.today.rawValue else {
                throw .invalid(point: "FormulaFunctions", reason: "\(function.name) can't be written as a function in a formula")
            }
            if let most = function.most, most < function.least {
                throw .invalid(point: "FormulaFunctions", reason: "\(function.name) takes at least \(function.least) and at most \(most)")
            }
        }
    }
}

extension PluginRegistrar {
    /// A function formulas may call, which takes values and gives a value.
    public mutating func formulaFunction(_ function: FormulaFunction) {
        contribute(function, to: FormulaFunctions.self)
    }
}
