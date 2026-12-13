import Canvas

// What a formula is worked out over. The evaluator knows the language and nothing of where shapes are kept: it asks a world, a
// step at a time, for all of what that step reads at once (the total of every order a customer has), so a world that keeps
// answers can bring them up to date together, and note each thing read. Two worlds are the engine's: the one that keeps every
// answer of the file, and the one that shows how an answer was come to.

/// The day, the names, the values and the lists formulas read. Asked on whichever thread the formula is worked out on,
/// which for one nested deeper than the caller's stack would hold is a thread of its own, while the caller's waits.
public protocol FormulaWorld: AnyObject {
    var today: FormulaDay { get }

    /// What each of these shapes answers to; nil for one that isn't there, and for one formulas read no names of (a type's own note).
    func subjects(_ shapes: [ShapeID]) throws(FormulaHalt) -> [FormulaSubject?]

    /// The names the shapes of a key answer to, for a row's far end and for the check that reads no shape.
    func names(for key: FormulaNamesKey) throws(FormulaHalt) -> FormulaNames

    /// What each of these shapes shows in a slot (a value's key, `$color`): typed or worked out; blank for one that shows nothing
    /// there, whose typed value isn't of the slot's kind, or whose own formula has a problem. (The world notes that last one: the
    /// formula goes on, so all it reads is read, and its answer is given up for a wait in the end.)
    func values(in slot: String, of shapes: [ShapeID]) throws(FormulaHalt) -> [FormulaValue]

    /// The shapes each of these leads to by `list`, in file order, with the arrow that led to each where one did: a shape comes once
    /// for each arrow. Throws a problem for a query that can't be asked (`No shape is titled Budget.`).
    func items(_ list: FormulaList, of shapes: [ShapeID]) throws(FormulaHalt) -> [[FormulaItem]]

    /// What a query in braces finds, in file order, for the shape the formula is for; nil where it is for none, which a query that
    /// says `:scope` then refuses.
    func found(by query: String, names: [String: ShapeID], for shape: ShapeID?) throws(FormulaHalt) -> [ShapeID]

    /// What each of these shapes is called; nil for one with no name.
    func titles(of shapes: [ShapeID]) throws(FormulaHalt) -> [String?]

    /// Whether any shape of the file, an arrow among them, has a value called this, whoever gives it, or any type or relationship
    /// defines one: a name some shapes lack is a slip only where this says no.
    func isValueSomewhere(_ name: String) throws(FormulaHalt) -> Bool

    /// What the values of the file called this are, whoever gives them: each giver's kind, once, and `.any` where a shape has one of
    /// its own (or anybody's guess); none where `isValueSomewhere` says no. It is what says, before any shape is asked, that a name
    /// read off a row's shapes is never what a test needs: such a shape may be more than its row says.
    func kinds(called name: String) throws(FormulaHalt) -> [FormulaKind]

    /// Whether any relationship of the file gives a row this name.
    func isRowSomewhere(_ name: String) throws(FormulaHalt) -> Bool

    /// What a part of a formula that reads nothing of the shape it is for came to, where the world keeps it once for the file; nil
    /// to have it worked out here (`FormulaEvaluator.evaluate(_:names:in:)` for a closed part is how a world works it out). Never asked
    /// for the part being worked out, nor where the formula is worked out to say what it read.
    func closedAnswer(of part: FormulaClosedPart, names: [String: ShapeID]) throws(FormulaHalt) -> FormulaPartAnswer?

    /// What a part that reads another shape alone came to for it, where the world keeps that once for the shapes that read it; nil to
    /// have it worked out here, as it is where there is something wrong with it. Never asked where the formula is worked out to say
    /// what it read.
    func sharedAnswer(of part: FormulaSharedPart, names: [String: ShapeID], on shape: ShapeID) throws(FormulaHalt) -> FormulaPartAnswer?

    // MARK: Only to word a problem

    // What a message adds to what a formula read: nothing kept may depend on these, so they note no read and throw nothing.

    /// The shapes a person would call this, in file order, compared by their letters and digits; none of a type's own notes, and no
    /// arrow.
    func shapes(called title: String) -> [ShapeID]

    /// What a shape shows in a slot, without that being a read.
    func glance(at slot: String, of shape: ShapeID) -> FormulaValue

    /// What shapes call the values that are numbers, the name most of them have first: what a formula is offered where it was given
    /// shapes of no kind it knows, and none to ask.
    func numberNames() -> [String]
}

/// What a world kept of a part of a formula: what it came to, and the names a formula that has it may have meant of its own shape.
public struct FormulaPartAnswer: Hashable, Sendable {
    public let value: FormulaValue
    public let lacks: [FormulaLack]

    public init(_ value: FormulaValue, lacks: [FormulaLack] = []) {
        self.value = value
        self.lacks = lacks
    }
}

/// A name that a test, a `.( )` or what a sort goes by asked of things that have none so called, each of them of some type. It adds
/// nothing there, and nothing is wrong, unless the shape the formula is for has one: then `me.` was left out, which a part that is
/// kept for every formula that has it can't know.
public struct FormulaLack: Hashable, Sendable {
    public let name: String
    /// What is said of it: `An Order has no “averageOrder”.`
    public let message: String
    /// Which of the part's names it is, in the order they stand: where it is in each formula that has the part, spaces and all.
    public let place: Int

    public init(name: String, message: String, place: Int) {
        self.name = name
        self.message = message
        self.place = place
    }
}

extension FormulaWorld {
    /// Where a world doesn't say, a value called so may be anything.
    public func kinds(called name: String) throws(FormulaHalt) -> [FormulaKind] { try isValueSomewhere(name) ? [.any] : [] }
    public func isRowSomewhere(_ name: String) throws(FormulaHalt) -> Bool { false }
    public func closedAnswer(of part: FormulaClosedPart, names: [String: ShapeID]) throws(FormulaHalt) -> FormulaPartAnswer? { nil }
    public func sharedAnswer(of part: FormulaSharedPart, names: [String: ShapeID], on shape: ShapeID) throws(FormulaHalt) -> FormulaPartAnswer? { nil }
    public func shapes(called title: String) -> [ShapeID] { [] }
    public func glance(at slot: String, of shape: ShapeID) -> FormulaValue { .blank }
    public func numberNames() -> [String] { [] }
}

extension FormulaWorld {
    /// The shape a person would call this, as a formula says it: in braces, with its value after it where it shows one alone
    /// (`{"Flights"}.cost`). Nil where none is called so.
    func shape(writtenAs name: String) throws(FormulaHalt) -> String? {
        let plain = FormulaWords.plain(name)
        for shape in shapes(called: name) {
            guard let title = try titles(of: [shape])[0], FormulaWords.plain(title) == plain else { continue }
            var said: [String] = []
            if let subject = try subjects([shape])[0] {
                for value in subject.names.values where !glance(at: value.key, of: shape).isBlank { said.append(value.label) }
                for name in subject.own where !glance(at: name, of: shape).isBlank { said.append(FormulaLookup.worded(name)) }
            }
            return "{" + FormulaPrinter.titled(title) + "}" + (said.count == 1 ? "." + (FormulaSpelling.bare(said[0]) ?? FormulaPrinter.quoted(said[0])) : "")
        }
        return nil
    }
}

/// Why working a formula out stopped.
public enum FormulaHalt: Error, Hashable, Sendable {
    /// For good: this is what is wrong.
    case problem(FormulaProblem)
    /// For now: something it reads isn't ready, and the world has noted what. It is worked out again, from its start, once it is.
    case notReady
}

/// A shape, as a formula reads it.
public struct FormulaSubject: Sendable {
    public let names: FormulaNames
    /// Values of its own that no giver names, by key, in its rows' order.
    public let own: [String]
    /// Whether it joins two shapes, so `from` and `to` say something of it.
    public let isArrow: Bool
    /// Whether it is a place on its own board, what is in it seen around it (a frame): looked into by a formula that reads what is
    /// inside the place it is in, where it has no value of the name read.
    public let isOpenPlace: Bool

    public init(names: FormulaNames, own: [String] = [], isArrow: Bool = false, isOpenPlace: Bool = false) {
        self.names = names
        // What fills a property is no value of the shape's.
        self.own = own.contains { $0.hasPrefix("$") } ? own.filter { !$0.hasPrefix("$") } : own
        self.isArrow = isArrow
        self.isOpenPlace = isOpenPlace
    }
}

/// A list of shapes one shape leads to.
public enum FormulaList: Hashable, Sendable {
    /// A row a relationship gives it.
    case row(FormulaNames.Row)
    /// What is directly in it, and no arrow.
    case inside
    /// What it is directly in: none or one.
    case parent
    /// What its arrows come from, and what they go to.
    case incoming, outgoing
    /// An arrow's ends.
    case from, to
}

/// A shape a list leads to, and the arrow that led to it; nil where none did.
public struct FormulaItem: Hashable, Sendable {
    public let shape: ShapeID
    public let via: ShapeID?

    public init(_ shape: ShapeID, via: ShapeID? = nil) {
        self.shape = shape
        self.via = via
    }
}
