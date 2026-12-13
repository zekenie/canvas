import Canvas

// What a shape answers to in a formula. Shapes with the same givers (a note's types) answer to the same names, so the names are
// made once for each list of givers (`FormulaNamesKey`) and shared by all of them: `FormulaNames`, a value held by reference and
// told apart by identity. What a shape answers to besides (a value of its own that no giver names) is read off its record.

/// What shapes with the same names share: the shapes that give them, in the order the shape lists them (a note's types). Empty
/// for a shape nothing gives names to.
public struct FormulaNamesKey: Hashable, Sendable {
    public let givers: [ShapeID]

    public init(_ givers: [ShapeID]) { self.givers = givers }
}

/// What a value can be: what a formula that fills it must come to.
public enum FormulaKind: Hashable, Sendable {
    case number, day, yesNo, text
    case choice([FormulaValue])
    /// Anything: a value nothing defines, and one that holds several or fields of its own.
    case any
}

/// The names shapes with the same givers answer to: the values they have, the rows their relationships give them, and the
/// properties a giver's formula fills.
public final class FormulaNames: Sendable {
    /// A value the givers define, in the order its rows have.
    public struct Value: Hashable, Sendable {
        /// What it is kept under: `averageOrder`.
        public let key: String
        /// What its row says: `average order`.
        public let label: String
        public let kind: FormulaKind
        /// The giver whose definition it is, and that definition's formula; nil for one typed on each shape.
        public let giver: ShapeID
        public let formula: FormulaText?

        public init(key: String, label: String, kind: FormulaKind, giver: ShapeID, formula: FormulaText? = nil) {
            self.key = key
            self.label = label
            self.kind = kind
            self.giver = giver
            self.formula = formula
        }
    }

    /// A row a relationship gives: the shapes at the other end of its arrows.
    public struct Row: Hashable, Sendable {
        /// What finds the row's arrows: a query whose `:scope` is the shape the row is on, and which end of each such arrow that
        /// shape is at. The row's shapes are at the other.
        public struct Search: Hashable, Sendable {
            public let query: String
            public let nearIsStart: Bool

            public init(query: String, nearIsStart: Bool) {
                self.query = query
                self.nearIsStart = nearIsStart
            }
        }

        /// What the row says: `orders`.
        public let label: String
        /// The arrows that declare it, any of which names it in a kept formula (`FormulaText.names`).
        public let declared: [ShapeID]
        /// One for a row whose shapes are always at one end; two for one read from both (a friend of a friend).
        public let searches: [Search]
        /// The names of what is at the other end, one for each kind of shape the row leads to.
        public let far: [FormulaNamesKey]

        public init(label: String, declared: [ShapeID], searches: [Search], far: [FormulaNamesKey]) {
            self.label = label
            self.declared = declared
            self.searches = searches
            self.far = far
        }

        // What a row is kept by is asked for each shape read: its label tells most apart.
        public func hash(into hasher: inout Hasher) {
            hasher.combine(label)
            hasher.combine(declared.first)
        }
    }

    /// What the givers say of a property that takes a formula under a name every shape has (`$color`).
    public struct Target: Hashable, Sendable {
        /// The giver whose formula it is, and the formula; nil for none.
        public let giver: ShapeID?
        public let formula: FormulaText?
        /// What the givers give each shape where no formula gives anything: a type's blue. Blank for nothing.
        public let given: FormulaValue

        public init(giver: ShapeID? = nil, formula: FormulaText? = nil, given: FormulaValue = .blank) {
            self.giver = giver
            self.formula = formula
            self.given = given
        }
    }

    /// What a giver checks each of its shapes by: a formula that is yes or no. It fills no value, so no row shows it and no formula
    /// reads it; what it comes to is asked for by its slot (`FormulaIndex.answer(of:_:from:)`).
    public struct Check: Hashable, Sendable {
        /// `$`, and what whoever makes it knows it by: `$rule:Done by its day.`
        public let slot: String
        public let giver: ShapeID
        public let formula: FormulaText
        /// What is said of one that comes to anything else than yes or no: `A rule is yes or no.`
        public let refusal: String

        public init(slot: String, giver: ShapeID, formula: FormulaText, refusal: String) {
            self.slot = slot
            self.giver = giver
            self.formula = formula
            self.refusal = refusal
        }

        /// What is wrong with an answer of it; nil for yes, no and nothing.
        func problem(with answer: FormulaValue) -> FormulaProblem? {
            switch answer {
            case .yes, .blank: nil
            case .number, .text, .day, .shape, .list, .group: FormulaProblem(.slip, short: "isn’t yes or no", message: refusal)
            }
        }
    }

    /// What every shape leads to others by, whatever rows it has: what is inside it, what it is in, what its arrows come from and go
    /// to, and an arrow's ends.
    public static let everyShapesLists: [String] = ([.inside, .parent, .incoming, .outgoing, .from, .to] as [FormulaWord]).map(\.rawValue)

    /// The one of them that looks into the places it holds: a value read of `inside` is taken from what is in a frame there too.
    public static let inside: String = FormulaWord.inside.rawValue

    /// What one of these shapes is called in a sentence (`An Order has no “totl”`): its first giver's title; nil for none.
    public let title: String?
    /// The first called by a name is the one it reads: of two givers' that give one name, whoever makes these puts the later's first,
    /// or leaves the other out.
    public let values: [Value]
    /// The first called by a name is the one it reads, where the formula's names don't say which.
    public let rows: [Row]
    /// By slot: `$color`.
    public let targets: [String: Target]
    /// What the givers check each of these shapes by, from whoever makes checks (`registrar.formulaChecks`): one for a slot and a giver.
    let checks: [Check]

    /// What each value is called by its letters and digits alone, for matching a name written another way.
    let plainValues: [(label: String, key: String)]
    let plainRows: [String]
    /// What the values are kept under.
    let defined: Set<String>

    public convenience init(title: String? = nil, values: [Value] = [], rows: [Row] = [], targets: [String: Target] = [:]) {
        self.init(title: title, values: values, rows: rows, targets: targets, checks: [])
    }

    private init(title: String?, values: [Value], rows: [Row], targets: [String: Target], checks: [Check]) {
        self.title = title
        self.values = values
        self.rows = rows
        self.targets = targets
        self.checks = checks
        plainValues = values.map { (FormulaWords.plain($0.label), FormulaWords.plain($0.key)) }
        plainRows = rows.map { FormulaWords.plain($0.label) }
        defined = Set(values.map(\.key))
    }

    /// The same names, with what the givers check their shapes by: of two with one slot and one giver, the first.
    func checking(_ checks: [Check]) -> FormulaNames {
        guard !checks.isEmpty else { return self }
        var seen: Set<[AnyHashable]> = []
        return FormulaNames(title: title, values: values, rows: rows, targets: targets, checks: checks.filter { seen.insert([$0.slot, $0.giver]).inserted })
    }
}

extension FormulaNames: Equatable {
    public static func == (a: FormulaNames, b: FormulaNames) -> Bool {
        a === b || (a.title == b.title && a.values == b.values && a.rows == b.rows && a.targets == b.targets && a.checks == b.checks)
    }

    /// Whether every name means the same in both: they may still differ in what fills a value (a type's formula changed).
    func readsAlike(_ other: FormulaNames) -> Bool {
        title == other.title && rows == other.rows && values.count == other.values.count
            && zip(values, other.values).allSatisfy { $0.key == $1.key && $0.label == $1.label && $0.kind == $1.kind }
    }
}
