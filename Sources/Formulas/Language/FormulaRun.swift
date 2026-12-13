import Canvas

// One working of one formula. It asks the world for what it reads a step at a time, for every shape of the step at once, and keeps
// what it was told for the rest of the run only: nothing outlives it, and it has no effects, so a run stopped by `notReady` is
// simply run again from the start. A formula is worked out for a list of frames (the item each bare name is read off), so a test
// or a `.( )` reads for all the items of a step together.

/// A value on its way through a path, with where it was read.
struct Entry {
    /// Never blank, never a list.
    var value: FormulaValue
    /// The shape the value is of: the shape itself for a shape, the shape it was read off for any other value; nil where it is not
    /// of one (a constant, what a function made, a name read off the formula's own shape).
    var shape: ShapeID?
    /// The arrow that led to it.
    var via: ShapeID?
    /// A place seen from the shape it is in: a frame that is looked into.
    var isPlace = false

    init(_ value: FormulaValue, shape: ShapeID? = nil, via: ShapeID? = nil, isPlace: Bool = false) {
        self.value = value
        self.shape = shape
        self.via = via
        self.isPlace = isPlace
    }

    /// A value read off a shape: a shape stands for itself.
    init(found value: FormulaValue) {
        self.init(value, shape: value.shapeID)
    }
}

/// What a bare name is read off, and what a step knows of the items it works on.
struct Frame {
    var item: Entry?
    /// The arrow that led to the item.
    var via: ShapeID?
    /// What is at the other end of the row the items came by, where one name says it.
    var far: KnownNames?
    /// The names asked of the items, where a test or a step asks for names.
    var asked: NamesAsked?
    var among: [Entry] = []
    /// Whether the item is the formula's own shape, said as `me`.
    var isOwn = false
    /// Whether what this frame reads is noted for a working (only the shape the formula is for).
    var isTraced = false
    /// Whether the formula itself is worked out for it, and not a test or a step of one, for an item.
    var isWhole = false
}

/// The bare names a test, a `.( )` or what a sort goes by asks of a list of items.
struct NamesAsked: Hashable {
    /// Those some of the items have: on one that has none it is blank.
    var ofSome: Set<String> = []
    /// Those none of them has, where each is of some type, which says what it can have.
    var ofNone: Set<String> = []
}

/// What a name read off a shape came to: a shape and the arrow that led to it, or a value.
enum Found {
    case shape(ShapeID, via: ShapeID?)
    case value(FormulaValue)
}

/// A name as written, as the text spells it, and the arrow it is bound to; and what it means on the names it was looked up in: a
/// step reads one name off a thousand shapes, and most of them share theirs.
final class NameKey {
    /// What a name is on the shapes that have these names.
    final class Meaning {
        let names: FormulaNames
        /// One the givers define.
        let value: ValueRef?
        let row: FormulaNames.Row?
        /// The row its arrow declares, which is that name's whatever else is called so.
        let boundRow: FormulaNames.Row?
        /// Where it is none, which of a shape's own values it is, of those the last one asked of had.
        fileprivate var own: (keys: [String], value: ValueRef?)?

        fileprivate init(of key: NameKey, in names: FormulaNames) {
            self.names = names
            boundRow = FormulaLookup.boundRow(named: key, in: names)
            value = FormulaLookup.value(named: key, in: names)
            row = boundRow ?? FormulaLookup.row(named: key, in: names)
        }
    }

    let written: String
    let plain: String
    /// The word of the language it is, if it is one.
    let word: FormulaWord?
    let bound: ShapeID?
    let order: FormulaText.NameOrder
    /// The latest looked up in, the longest kept given up first.
    private var meanings: [Meaning] = []
    private var oldest = 0

    init(written: String, plain: String, bound: ShapeID?, order: FormulaText.NameOrder) {
        self.written = written
        self.plain = plain
        self.bound = bound
        self.order = order
        word = FormulaWord(rawValue: plain)
    }

    func meaning(in names: FormulaNames) -> Meaning {
        for meaning in meanings where meaning.names === names { return meaning }
        let meaning = Meaning(of: self, in: names)
        if meanings.count < 16 {
            meanings.append(meaning)
        } else {
            meanings[oldest] = meaning
            oldest = (oldest + 1) % meanings.count
        }
        return meaning
    }

    /// Which of a shape's values it is.
    func value(in subject: FormulaSubject) -> ValueRef? {
        let meaning = meaning(in: subject.names)
        if meaning.value != nil || subject.own.isEmpty { return meaning.value }
        if let own = meaning.own, own.keys == subject.own { return own.value }
        let value = FormulaLookup.value(named: self, ofItsOwn: subject.own)
        meaning.own = (subject.own, value)
        return value
    }
}

final class FormulaRun {
    let world: any FormulaWorld
    let tree: FormulaTree
    let bound: FormulaBinding
    let me: ShapeID?
    let functions: FormulaFunctionTable
    let isExplaining: Bool
    /// Where what is worked out is in the tree.
    let whole: Range<Int>
    let closed: [Range<Int>: FormulaClosedPart]
    /// Asked for by a formula that says it, or shows a day: a world that notes what is read moves no other as the day does.
    private(set) lazy var today = world.today
    private lazy var characters = Array(tree.text)

    private var subjects: [ShapeID: FormulaSubject?] = [:]
    private var values: [String: [ShapeID: FormulaValue]] = [:]
    private var lists: [FormulaList: [ShapeID: [FormulaItem]]] = [:]
    private var titles: [ShapeID: String?] = [:]
    private var found: [String: [ShapeID]] = [:]
    private var valueSomewhere: [String: Bool] = [:]
    private var rowSomewhere: [String: Bool] = [:]
    /// What a part gives, told from names: what a message says of a part that found nothing.
    private(set) lazy var typer = FormulaTyper(world: world, bound: bound)

    /// The first row of the formula's own shape it read that has nothing in it, as the row is called.
    private(set) var emptyRow: String?

    /// The names it asked of items that have none of them (`NamesAsked.ofNone`), its own shape having none either.
    var lacked: [FormulaLack] = []

    /// What was read, by part, for a working.
    var reads: [Range<Int>: ReadBuilder] = [:]
    var readOrder: [Range<Int>] = []

    /// What each name written means, kept so a name is spelled out once.
    private var keys: [String: NameKey] = [:]

    /// `part` is the closed part being worked out, where it isn't the whole formula that is: the world is asked for every other.
    init(world: any FormulaWorld, tree: FormulaTree, part: FormulaClosedPart?, bound: FormulaBinding, me: ShapeID?, functions: FormulaFunctionTable, isExplaining: Bool) {
        self.world = world
        self.tree = tree
        self.bound = bound
        self.me = me
        self.functions = functions
        self.isExplaining = isExplaining
        whole = (part?.node ?? tree.root).range
        closed = isExplaining ? [:] : Dictionary(uniqueKeysWithValues: tree.closedParts.filter { $0.range != part?.range }.map { ($0.range, $0) })
    }

    func key(_ written: String) -> NameKey {
        if let key = keys[written] { return key }
        let key = bound.key(written)
        keys[written] = key
        return key
    }

    /// Notes a row of the formula's own shape that came to nothing, where `meant` is one and the formula itself read it.
    func noteEmpty(_ meant: Meant?, in frames: [Frame]) {
        guard emptyRow == nil, frames.count == 1, frames[0].isWhole, case .resolved(.row(let row), _)? = meant else { return }
        emptyRow = row.label
    }

    // MARK: Halting

    /// The formula's own slip.
    func halt(_ message: String, hint: String? = nil, at range: Range<Int>?, wanting wanted: FormulaProblem.Wanted? = nil) -> FormulaHalt {
        .problem(FormulaProblem(.slip, short: "doesn’t read", message: message, hint: hint, range: range, wanted: wanted))
    }

    /// What one shape's values did to the formula.
    func halt(_ kind: FormulaProblem.Kind, _ short: String, _ message: String, hint: String? = nil, at range: Range<Int>?,
              shapes: [ShapeID] = [], options: [String] = []) -> FormulaHalt {
        .problem(FormulaProblem(kind, short: short, message: message, hint: hint, range: range, shapes: shapes, options: options))
    }

    /// The characters of the formula as written.
    func written(_ range: Range<Int>) -> String {
        String(characters[range])
    }

    // MARK: Reads, kept for the run

    /// The shapes a table says nothing of yet, each once, with a place made for what it is to say of each.
    private static func missing<Value>(_ shapes: [ShapeID], in table: inout [ShapeID: Value], until told: Value) -> [ShapeID] {
        var missing: [ShapeID] = []
        missing.reserveCapacity(shapes.count)
        if table.count + shapes.count > 2 * table.capacity { table.reserveCapacity(table.count + shapes.count) }
        for shape in shapes where table.index(forKey: shape) == nil {
            table[shape] = told
            missing.append(shape)
        }
        return missing
    }

    func subject(_ shape: ShapeID) throws(FormulaHalt) -> FormulaSubject? {
        if let kept = subjects[shape] { return kept }
        try prefetchSubjects([shape])
        return subjects[shape] ?? nil
    }

    func prefetchSubjects(_ shapes: [ShapeID]) throws(FormulaHalt) {
        let missing = Self.missing(shapes, in: &subjects, until: nil)
        guard !missing.isEmpty else { return }
        let answers = try world.subjects(missing)
        for (shape, answer) in zip(missing, answers) { subjects[shape] = .some(answer) }
    }

    func value(in slot: String, of shape: ShapeID) throws(FormulaHalt) -> FormulaValue {
        if let kept = values[slot]?[shape] { return kept }
        try prefetchValues(in: slot, of: [shape])
        return values[slot]?[shape] ?? .blank
    }

    func prefetchValues(in slot: String, of shapes: [ShapeID]) throws(FormulaHalt) {
        let missing = Self.missing(shapes, in: &values[slot, default: [:]], until: .blank)
        guard !missing.isEmpty else { return }
        let answers = try world.values(in: slot, of: missing)
        for (shape, answer) in zip(missing, answers) where !answer.isBlank { values[slot, default: [:]][shape] = answer }
    }

    func items(_ list: FormulaList, of shape: ShapeID) throws(FormulaHalt) -> [FormulaItem] {
        if let kept = lists[list]?[shape] { return kept }
        try prefetchItems(list, of: [shape])
        return lists[list]?[shape] ?? []
    }

    func prefetchItems(_ list: FormulaList, of shapes: [ShapeID]) throws(FormulaHalt) {
        let missing = Self.missing(shapes, in: &lists[list, default: [:]], until: [])
        guard !missing.isEmpty else { return }
        let answers = try world.items(list, of: missing)
        for (shape, answer) in zip(missing, answers) where !answer.isEmpty { lists[list, default: [:]][shape] = answer }
    }

    func title(of shape: ShapeID) throws(FormulaHalt) -> String? {
        if let kept = titles[shape] { return kept }
        try prefetchTitles([shape])
        return titles[shape] ?? nil
    }

    func prefetchTitles(_ shapes: [ShapeID]) throws(FormulaHalt) {
        let missing = Self.missing(shapes, in: &titles, until: nil)
        guard !missing.isEmpty else { return }
        let answers = try world.titles(of: missing)
        for (shape, answer) in zip(missing, answers) { titles[shape] = .some(answer) }
    }

    /// What the query in braces at `range` finds.
    func shapes(foundBy query: String, at range: Range<Int>) throws(FormulaHalt) -> [ShapeID] {
        if let kept = found[query] { return kept }
        do throws(FormulaHalt) {
            let answer = try world.found(by: query, names: bound.shapes, for: me)
            found[query] = answer
            return answer
        } catch {
            // The world says what is wrong with a query, and where in it, and not where in the formula it stands.
            guard case .problem(let problem) = error else { throw error }
            throw .problem(problem.placed(in: FormulaQueryUse(text: query, range: range), of: tree))
        }
    }

    /// Whether any shape of the file has a value or a row called this: then one that has none is only without it.
    func isSomewhere(_ name: String) throws(FormulaHalt) -> Bool {
        if try isValueSomewhere(name) { return true }
        return try isRowSomewhere(name)
    }

    func isValueSomewhere(_ name: String) throws(FormulaHalt) -> Bool {
        if let kept = valueSomewhere[name] { return kept }
        let answer = try world.isValueSomewhere(name)
        valueSomewhere[name] = answer
        return answer
    }

    func isRowSomewhere(_ name: String) throws(FormulaHalt) -> Bool {
        if let kept = rowSomewhere[name] { return kept }
        let answer = try world.isRowSomewhere(name)
        rowSomewhere[name] = answer
        return answer
    }
}

extension FormulaNode {
    /// The name a part that reads starts from, where it starts from one, and how many steps follow.
    var start: (name: String?, steps: Int) {
        switch content {
        case .name(let name): (name, 0)
        case .path(let root, let steps): if case .name(let name) = root.content { (name, steps.count) } else { (nil, steps.count) }
        default: (nil, 0)
        }
    }
}

/// What one part read, as it is made.
final class ReadBuilder {
    let range: Range<Int>
    let name: String?
    let steps: Int
    var items: [Entry] = []
    var turnedAway: [(entry: Entry, test: Range<Int>)] = []
    var withoutValue: [FormulaWorking.Without] = []
    var arrows: [ShapeID] = []

    init(range: Range<Int>, name: String?, steps: Int) {
        self.range = range
        self.name = name
        self.steps = steps
    }
}
