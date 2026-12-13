import Canvas

// A formula read once: a tree of parts, each knowing the characters of the text it was read from. Reading knows no name and no
// function: what a name means is the shape's, and which functions there are is the table's (`FormulaFunctionTable`), so a plugin
// can add one. What it does find is where the formula reads (each name, each query in braces) and which parts of it say the same
// for every shape (`closedParts`), so whoever keeps answers can keep those once.

/// How two things are put together: the operators of a formula, from the loosest to the tightest.
public enum FormulaOperator: String, Hashable, Sendable {
    case or, and
    case equal = "=", notEqual = "!=", less = "<", lessOrEqual = "<=", greater = ">", greaterOrEqual = ">="
    /// Joins text.
    case join = "&"
    case add = "+", subtract = "-", multiply = "*", divide = "/"

    /// How tightly it binds: a higher one is worked out first.
    var level: Int {
        switch self {
        case .or: 1
        case .and: 2
        case .equal, .notEqual, .less, .lessOrEqual, .greater, .greaterOrEqual: 4
        case .join: 5
        case .add, .subtract: 6
        case .multiply, .divide: 7
        }
    }

    var isComparison: Bool { level == 4 }
}

/// A part of a formula, with the characters it was read from (a range of the text, in characters).
public struct FormulaNode: Hashable, Sendable {
    public let range: Range<Int>
    public let content: Content
    /// How deep the tree is below, and with, this part.
    let depth: Int

    init(_ range: Range<Int>, _ content: Content) {
        self.range = range
        self.content = content
        depth = 1 + (content.parts.map(\.depth).max() ?? 0)
    }

    public indirect enum Content: Hashable, Sendable {
        /// A number, words, a day, `yes`, `no` or `blank`.
        case constant(FormulaValue)
        /// A name as its row spells it, spaces and all: `placed by`, `averageOrder`.
        case name(String)
        /// A query in braces, as written between them.
        case query(String)
        /// What follows a dot or stands in square brackets after something.
        case path(FormulaNode, [Step])
        case not(FormulaNode)
        case minus(FormulaNode)
        case binary(FormulaOperator, FormulaNode, FormulaNode)
        case call(Call)

        /// The parts one level down.
        var parts: [FormulaNode] {
            switch self {
            case .constant, .name, .query: []
            case .path(let root, let steps): [root] + steps.compactMap(\.part)
            case .not(let part), .minus(let part): [part]
            case .binary(_, let left, let right): [left, right]
            case .call(let call): call.arguments
            }
        }
    }

    /// One step after something: a dot and a name, a dot and something worked out for each (`.( )`), or a test (`[ ]`).
    public struct Step: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case name(String)
            case each(FormulaNode)
            case test(FormulaNode)
        }

        /// From the dot or the bracket to the end of the step.
        public let range: Range<Int>
        public let kind: Kind

        init(_ range: Range<Int>, _ kind: Kind) {
            self.range = range
            self.kind = kind
        }

        var part: FormulaNode? {
            switch kind {
            case .name: nil
            case .each(let part), .test(let part): part
            }
        }
    }

    /// A function called by its name, written in any case, with what it is given.
    public struct Call: Hashable, Sendable {
        /// In lower case.
        public let name: String
        public let nameRange: Range<Int>
        public let arguments: [FormulaNode]
    }
}

/// Where a name stands: on the formula's own shape, on what a step or a test works on, or after a dot.
public struct FormulaNameUse: Hashable, Sendable {
    public enum Place: Hashable, Sendable {
        /// Read off the shape the formula is for.
        case shape
        /// Read off the item a test or a `.( )` works on.
        case item
        /// After a dot, off what came before.
        case step
    }

    public let name: String
    public let range: Range<Int>
    public let place: Place
}

/// A query in braces, as written between them.
public struct FormulaQueryUse: Hashable, Sendable {
    public let text: String
    /// From the `{` to the `}`.
    public let range: Range<Int>
}

/// A part of a formula that reads shapes: a name, a query in braces, or either followed by steps.
public struct FormulaReference: Hashable, Sendable {
    public let node: FormulaNode
    /// The function it is directly an argument of, in lower case.
    public let argumentOf: String?

    public var range: Range<Int> { node.range }
}

/// A part of a formula that says the same for every shape it is for (it reads no name of the shape, not `me`, not `:scope`) and
/// reads something: `sum({:is-a("Task")}.points)`. The largest such parts only. Its text names it whatever formula it stands in.
public struct FormulaClosedPart: Hashable, Sendable {
    public let node: FormulaNode
    /// The part written out the same way whatever it was written like: spaces, quotes and case don't count. Two parts are the
    /// same part when their texts are.
    public let text: String
    /// The formula it stands in, which says where it is and what its problems say.
    public let formula: FormulaTree

    public var range: Range<Int> { node.range }

    public static func == (a: FormulaClosedPart, b: FormulaClosedPart) -> Bool { a.text == b.text }
    public func hash(into hasher: inout Hasher) { hasher.combine(text) }
}

/// A part that comes to one value of what another shape leads to, read off one name of the formula's own: the total in
/// `total / sum(placedBy.orders.total)`. Every order of a customer reads the same one, so a world that keeps answers may keep it once
/// for that customer.
public struct FormulaSharedPart: Hashable, Sendable {
    /// What the other shape is called by: `placedBy`.
    let root: FormulaNode
    /// The first thing read of it.
    let first: String
    /// The part as that shape's own formula would say it, written out in one way: `sum(me.orders.total)`.
    public let text: String
}

/// A formula read: its parts, where they are in the text, and what they read.
public struct FormulaTree: Hashable, Sendable {
    /// A longer text is refused.
    public static let maxLength = 10_000
    /// A formula nested deeper is refused, whatever it nests in (brackets, a chain of operators).
    public static let maxDepth = 100

    /// As given: the ranges are into this, in characters. A leading `=` is no part of the formula.
    public let text: String
    public let root: FormulaNode
    /// Every name, in the order it is written.
    public let names: [FormulaNameUse]
    public let queries: [FormulaQueryUse]
    /// The parts that read shapes, the largest each, in the order written (not those inside a test or a step: those are worked out
    /// for each shape the part reads).
    public let references: [FormulaReference]

    /// Reads a formula, or says what is wrong with how it is written: a text that stops before it is whole (a bracket or a quote
    /// not closed) is `.unfinished`, any other mistake a `.slip`. Never traps, on any text.
    public init(reading text: String) throws(FormulaProblem) {
        var reader = FormulaReader(text)
        let levels = try reader.readTokens()
        let (root, analysis, closed) = try FormulaStack.run(levels: levels) { () throws(FormulaProblem) in
            let root = try reader.readTree(), analysis = FormulaAnalysis(root)
            return (root, analysis, analysis.closed.map { Closed(node: $0, text: FormulaPrinter.text(of: $0)) })
        }
        self.text = text
        self.root = root
        names = analysis.names
        queries = analysis.queries
        references = analysis.references
        self.closed = closed
        shared = analysis.shared
    }

    /// The characters that are a part of a query in braces, which are its own from the first that is no space.
    func range(of part: Range<Int>, in query: FormulaQueryUse) -> Range<Int> {
        let inside = Array(text)[query.range].dropFirst()
        let start = query.range.upperBound - inside.drop(while: \.isWhitespace).count
        return (start + part.lowerBound ..< start + part.upperBound).clamped(to: query.range)
    }

    /// The parts that say the same for every shape the formula is for.
    public var closedParts: [FormulaClosedPart] {
        closed.map { FormulaClosedPart(node: $0.node, text: $0.text, formula: self) }
    }

    private struct Closed: Hashable {
        let node: FormulaNode
        let text: String
    }

    private let closed: [Closed]

    /// The parts that may be kept once for another shape, by where they are.
    let shared: [Range<Int>: FormulaSharedPart]

    /// The tree written out in one way, whatever it was written like: reading it again gives the same tree.
    public var canonical: String { FormulaStack.run(levels: root.depth) { FormulaPrinter.text(of: root) } }
}
