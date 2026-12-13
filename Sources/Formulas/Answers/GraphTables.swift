import Canvas

// What the graph of answers is kept in: tables of rows, each row known by its place in its table. A graph holds tens of thousands
// of nodes that read each other, so one names another by a small number and not by a reference: nothing is counted as it is
// followed, and letting go of a graph, or cutting a run short, follows no chain of objects.

/// A row's place in its table.
struct Ref<Row>: Hashable {
    private let place: Int32

    init(_ place: Int) { self.place = Int32(place) }

    var index: Int { Int(place) }
}

/// Rows. A place means the same row until that is given back, and then whichever is added next.
struct Table<Row> {
    private var rows: [Row] = []
    private var free: [Ref<Row>] = []

    /// How many places there are, those given back among them.
    var count: Int { rows.count }

    /// Where the next row added goes.
    var next: Ref<Row> { free.last ?? Ref(rows.count) }

    @discardableResult
    mutating func add(_ row: Row) -> Ref<Row> {
        if let place = free.popLast() {
            rows[place.index] = row
            return place
        }
        rows.append(row)
        return Ref(rows.count - 1)
    }

    /// Gives back the place of a row that nothing names any more.
    mutating func giveBack(_ ref: Ref<Row>) { free.append(ref) }

    subscript(ref: Ref<Row>) -> Row {
        _read { yield rows[ref.index] }
        _modify { yield &rows[ref.index] }
    }
}

/// Some rows of a table, each once, in no order: those that read a node, the lists a shape is in. Most are one or two and a few are
/// thousands, so a short one is looked through and a long one is a set.
struct RefSet<Row> {
    private var few: [Ref<Row>] = []
    private var many: Set<Ref<Row>>?

    private static var most: Int { 64 }

    var isEmpty: Bool { many?.isEmpty ?? few.isEmpty }
    var count: Int { many?.count ?? few.count }

    mutating func insert(_ ref: Ref<Row>) {
        if many != nil {
            many?.insert(ref)
        } else if !few.contains(ref) {
            few.append(ref)
            if few.count > Self.most {
                many = Set(few)
                few = []
            }
        }
    }

    mutating func remove(_ ref: Ref<Row>) {
        if many != nil {
            many?.remove(ref)
        } else if let place = few.firstIndex(of: ref) {
            few.swapAt(place, few.count - 1)
            few.removeLast()
        }
    }

    func forEach(_ body: (Ref<Row>) -> Void) {
        if let many { many.forEach(body) } else { few.forEach(body) }
    }
}

typealias NodeRef = Ref<Node>
typealias ShapeRef = Ref<KnownShape>
typealias SlotRef = Ref<Slot>
typealias CellRef = Ref<Cell>
typealias FormulaRef = Ref<KnownFormula>
typealias TextRef = Ref<KnownText>
typealias KeyRef = Ref<KnownKey>
typealias ListRef = Ref<KnownList>
typealias QueryRef = Ref<KnownQuery>
typealias RowRef = Ref<KnownRow>
typealias NameRef = Ref<KnownName>
typealias CheckRef = Ref<KnownCheck>

// MARK: Nodes

/// What a formula or a value came to, as the formulas that read it take it.
enum Outcome: Hashable, Sendable {
    case value(FormulaValue)
    /// A part's, with the names a formula that has it may have meant of its own shape.
    indirect case part(FormulaPartAnswer)
    /// Nothing, for want of anything in this row of its shape.
    case nothing(in: String)
    /// Its own trouble: a slip, words where a number goes, an answer that doesn't fit.
    indirect case problem(FormulaProblem)
    /// It reads itself, by way of these shapes, in file order.
    case loop([ShapeID])
    /// It read something with trouble of its own, which has no value.
    indirect case waits(Trouble)

    static let blank = Outcome.value(.blank)

    /// What a formula that reads it gets: blank for one with no value.
    var value: FormulaValue {
        switch self {
        case .value(let value): value
        case .part(let answer): answer.value
        case .nothing, .problem, .loop, .waits: .blank
        }
    }

    /// Whether it is an answer, and that is nothing.
    var isBlank: Bool {
        switch self {
        case .value, .part: value.isBlank
        case .nothing: true
        case .problem, .loop, .waits: false
        }
    }

    var emptyRow: String? { if case .nothing(let row) = self { row } else { nil } }

    var isLoop: Bool { if case .loop = self { true } else { false } }

    /// What something that reads it waits for, `shape` being whose it is: the trouble at the root of it.
    func trouble(of shape: ShapeID) -> Trouble? {
        switch self {
        case .value, .part, .nothing: nil
        case .problem(let problem): Trouble(shape: shape, problem: problem)
        case .loop: Trouble(shape: shape, problem: nil)
        case .waits(let trouble): trouble
        }
    }
}

/// What something waits for: whose trouble it is, and what.
struct Trouble: Hashable, Sendable {
    /// A shape, or the giver whose formula has a slip.
    let shape: ShapeID
    /// The giver's slot the slip is in; nil for a shape's trouble.
    var slot: String?
    /// Nil for a loop: who is in it is said on each of them.
    let problem: FormulaProblem?
}

/// One thing the graph keeps up to date, with what it was come to from.
struct Node {
    enum Role {
        /// What a shape shows in one slot.
        case cell(CellRef)
        /// What one formula comes to on one shape, or a part of some: for no shape, or for the one shape it reads.
        case formula(FormulaRef)
        /// What a shape answers to, and what the shapes of a key do.
        case subject(ShapeRef)
        case names(KeyRef)
        /// The shapes one leads to.
        case list(ListRef)
        case title(ShapeRef)
        /// Whether a name is anybody's.
        case somewhere(NameRef)
        /// What is wrong with a formula for the shapes of a key, before any of them is asked.
        case check(CheckRef)
        case today
        /// Let go of.
        case gone
    }

    enum Mark {
        /// It is what working it out now would give.
        case settled
        /// Something it was come to from, however far down, came out different: what it read is looked at before it is worked out.
        case doubted
        /// It is to be worked out.
        case stale
    }

    var role: Role
    var mark = Mark.stale
    var outcome = Outcome.blank
    /// What it read, each once, in the order it first did. A formula reads in an order that depends on nothing but what it has read
    /// so far: while those before one are as they were, that one is read again.
    var reads: [NodeRef] = []
    var readers = RefSet<Node>()
    /// The change (`FormulaGraph.revision`) it last came out different in, and the one it was last found right in; 0 for never.
    var changedAt: Int32 = 0
    var checkedAt: Int32 = 0

    // While a run has it in hand: when it was met, counted from 1; the earliest of those still open that it leads back to; and
    // whether it is open itself: met, and not known yet to be out of a loop.
    var met = 0
    var leadsTo = 0
    var isOpen = false

    /// The reading (`FormulaGraph.reading`) that last noted it, and the last comparison of what something read that came by it.
    var notedIn = 0
    var comparedIn = 0

    init(_ role: Role) { self.role = role }
}

/// A formula that fills a cell, or a part of one that is worked out once for all that have it.
struct KnownFormula {
    var text: TextRef
    /// What it fills; nil for a part.
    let cell: CellRef?
    /// The shape a part is for; nil for one that is the same for every shape.
    var asOf: ShapeRef?
    let source: FormulaSource
    let node: NodeRef
}

/// A formula's text, read once.
struct KnownText {
    let formula: FormulaText
    let tree: Result<FormulaTree, FormulaProblem>
}

/// What formulas fill, by name: `averageOrder`, `$color`.
struct Slot {
    let name: String

    /// Whether it is a property every shape has and not a value with a name: one that comes to nothing gives way to the next below it.
    var isProperty: Bool { name.hasPrefix("$") }
}

/// What a shape shows in one slot: what is typed there, else what the nearest of its formulas gives, else what it is given.
struct Cell {
    let shape: ShapeRef
    let slot: SlotRef
    let node: NodeRef
    /// What is typed, as a formula reads it (blank for what isn't of the slot's kind); nil for nothing.
    var typed: FormulaValue?
    /// The formulas that fill it, the nearest first: the shape's own, then its giver's.
    var formulas: [FormulaRef] = []
    var given = FormulaValue.blank
}

// MARK: Shapes

/// A shape the graph has come by.
struct KnownShape {
    /// What a shape answers to, beside what its givers' names say.
    struct Says: Equatable {
        let kind: ShapeKind
        /// Nil for one formulas read no names of.
        var key: KeyRef?
        /// Values of its own that no giver names.
        var own: [String] = []
    }

    let id: ShapeID
    /// Whether the file has been read for it: not for one known only as what a list went by; and whether it is to be read again.
    var isRead = false
    var isUnread = false
    /// Nil for one that isn't there.
    var says: Says?
    /// Made once something reads it.
    var subject: NodeRef?
    var title: NodeRef?
    var cells: [CellRef] = []
    /// The lists that went by it, so a change to it may change them; those that went by its edges, so one that comes to it or goes
    /// from it may; and the lists it is in.
    var met = RefSet<KnownList>()
    var edged = RefSet<KnownList>()
    var held = RefSet<KnownList>()
    /// The gathering (`FormulaGraph.refs`) that last came by it.
    var gatheredIn = 0
}

/// A formula as the shapes of a key have it, looked at before any of them is asked.
struct KnownCheck {
    struct Key: Hashable {
        let key: KeyRef
        let text: TextRef
    }

    let key: Key
    let node: NodeRef
}

/// What shapes with the same givers answer to, and which shapes those are.
struct KnownKey {
    /// A formula its givers have for each of the shapes.
    struct Given {
        let slot: SlotRef
        let text: TextRef
        let source: FormulaSource
        /// Whether it checks the shapes and fills no value of theirs.
        var isCheck = false
    }

    let key: FormulaNamesKey
    /// Whether it is one giver of the file by itself: what is wrong with its formulas is said whether or not any shape has them.
    var isGiver = false
    /// Nil until the main actor has said.
    var names: FormulaNames?
    /// The formulas its givers have.
    var given: [Given] = []
    /// The shapes read that have it.
    var shapes = RefSet<KnownShape>()
    /// Made once something reads the names themselves, of no shape.
    var node: NodeRef?
}
