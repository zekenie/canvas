import Canvas

/// Why a formula has no answer: the formula's own slip, the same for every shape it is for, or what one shape's values did to it.
/// Said in two parts, so a face can join them (`Nothing is called “ordrs”; “orders”?`) and the command line can keep them apart.
public struct FormulaProblem: Error, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// The formula doesn't read, or names what nothing is called: said once, where the formula is.
        case slip
        /// The formula stops before it is whole (a bracket or a quote not closed yet): a slip to keep quiet about while it is typed.
        case unfinished
        /// What it read can't be worked with: words where one number goes, several values where one fits.
        case value
        /// The answer can't be what it fills: `Region is East or West.`
        case unfit
        /// The cell reads itself, by however many others.
        case loop
        /// Something it reads has a problem of its own (a loop, a slip): it is blank, and the trouble is that one's.
        case waits
    }

    /// What goes at the place of a problem, which what is written there isn't.
    public enum Wanted: Hashable, Sendable {
        /// A name that something there is called.
        case name
        /// A value, where shapes stand: one of theirs.
        case value(FormulaWanted)
    }

    public let kind: Kind
    /// What stands where the answer would: `doesn’t read`, `loops`, `waits for Design`.
    public let short: String
    /// A sentence, with its period: `Nothing is called “ordrs”.`
    public let message: String
    /// What was meant, as it would be written where the problem is (`range`): `orders`. Nil when there is nothing to offer.
    public internal(set) var hint: String?
    /// What to do about it, in words, where nothing written in its place would do: `put a query before the formula, to say which
    /// shapes`. Never beside a hint.
    public let advice: String?
    /// Where in the formula's text, in characters; nil for a problem of the whole. Of words in quotes that are wrong, what is between
    /// the quotes.
    public internal(set) var range: Range<Int>?
    /// The shapes it is about: a loop's, in file order; the one waited for; the one that holds the words.
    public let shapes: [ShapeID]
    /// What could be written instead, to be listed each with its answer: what the values shapes hold are called (`points`, `severity`),
    /// each read off what the problem is at, the likeliest first; or the ways of making one of several (`sum`, `avg`), each round it.
    public internal(set) var options: [String]
    /// What is wanted where the problem is, for whoever knows the shapes at hand and so has more to offer than the hint. Nil for a problem
    /// that is neither of a name nor of shapes where a value goes.
    public let wanted: Wanted?

    public init(_ kind: Kind, short: String, message: String, hint: String? = nil, range: Range<Int>? = nil, shapes: [ShapeID] = [],
                options: [String] = [], advice: String? = nil, wanted: Wanted? = nil) {
        self.kind = kind
        self.short = short
        self.message = message
        self.hint = hint
        self.range = range
        self.shapes = shapes
        self.options = options
        self.advice = advice
        self.wanted = wanted
    }

    /// The same, at a place in a formula.
    func placed(at range: Range<Int>?) -> FormulaProblem {
        var placed = self
        placed.range = range
        return placed
    }

    /// The same with what was meant as `other` tells it, where that is the same thing found wrong: a slip found from the names alone
    /// only guesses at what the shapes themselves have.
    func hinted(by other: FormulaProblem?) -> FormulaProblem {
        guard let other, other.message == message, let hint = other.hint else { return self }
        var hinted = self
        hinted.hint = hint
        if !other.options.isEmpty { hinted.options = other.options }
        return hinted
    }

    /// What is wrong with a query, whose own place is in the query, at the part of a formula that is it.
    func placed(in query: FormulaQueryUse, of tree: FormulaTree) -> FormulaProblem {
        placed(at: range.map { tree.range(of: $0, in: query) } ?? query.range)
    }

    /// In one line, as the app says it: the message, its hint offered as a question in place of the period, or what to do about it.
    public var line: String {
        guard let more = hint.map({ "“\($0)”?" }) ?? advice.map({ $0 + "." }) else { return message }
        return (message.hasSuffix(".") ? String(message.dropLast()) : message) + "; " + more
    }
}
