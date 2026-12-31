import Canvas
import Queries
import Topology

// What every formula of the file came to, and what each read. A node is one thing kept up to date: what a shape shows in one slot
// (a cell), what one formula comes to on one shape, what a shape answers to, a list of shapes, a title. A cell and a formula are
// come to from other nodes, and worked out again when one of those came out different; every other node is read off the file.
//
// A change to the file is taken in (`GraphIntake`): the shapes it wrote are read again, the lists it may have changed asked again,
// and only from what came out different is everything that reads it, however far, marked. A run (`GraphRun`) then works out what is
// marked, a node after what it reads, and tells loops whole. All of it can stop between any two things, for a deadline, a newer
// change or something only the main actor can say: what is done is done, and what is not is still marked.
//
// One thread at a time has it: the main actor, or a run off it that was handed it whole.

/// What the plugins say that formulas go by: the same for as long as an editor lasts, and for any thread.
struct FormulaRules: Sendable {
    let naming: FormulaNaming?
    let checking: [FormulaChecking]
    let functions: FormulaFunctionTable
    let checker: FormulaChecker
    let live: FormulaLiveValues
    private let targets: [ShapeKind: [String: any FormulaTarget]]
    /// The kinds whose shapes hold shapes on the board they are on, what is in them seen around them (a frame).
    private let openKinds: Set<ShapeKind>
    /// The kinds whose shapes have a box: any other joins shapes (an arrow), and is not what is inside a place.
    private let boxKinds: Set<ShapeKind>

    @MainActor
    init(registry: Registry) {
        naming = registry.contributions(to: FormulaNamings.self).first?.value
        checking = registry.contributions(to: FormulaChecks.self).map(\.value)
        functions = FormulaFunctionTable(registry: registry)
        checker = FormulaChecker(functions: functions)
        live = FormulaLiveValues(registry: registry)
        openKinds = registry.containingKinds
        boxKinds = Set(registry.kinds.filter { kind in registry.definition(for: kind).map { type(of: $0).hasBox } ?? false })
        var targets: [ShapeKind: [String: any FormulaTarget]] = [:]
        for kind in registry.kinds {
            for target in registry.contributions(to: FormulaTargets.self, for: kind) { targets[kind, default: [:]][type(of: target).slot] = target }
        }
        self.targets = targets
    }

    /// The property a slot fills on a kind's shapes, where a formula may: nil for one the kind doesn't hold.
    func target(_ slot: String, of kind: ShapeKind?) -> (any FormulaTarget)? {
        // Asked for each answer, and most fill a value.
        guard slot.utf8.first == UInt8(ascii: "$"), let targets = kind.flatMap({ targets[$0] }) else { return nil }
        // One of many is filed under what all of them begin with.
        let found = targets[slot] ?? slot.firstIndex(of: ":").flatMap { targets[String(slot[..<$0])] }
        return found.flatMap { type(of: $0).takes(slot) ? $0 : nil }
    }

    /// Whether several things may be what fills a slot of a kind's shapes.
    func holdsSeveral(_ slot: String, of kind: ShapeKind?) -> Bool {
        target(slot, of: kind).map { type(of: $0).holdsSeveral } ?? false
    }

    /// Whether what is in the kind's shapes is seen around them.
    func isOpenPlace(_ kind: ShapeKind) -> Bool { openKinds.contains(kind) }

    /// Whether the kind's shapes have a place of their own on a board, and do not join others.
    func hasBox(_ kind: ShapeKind) -> Bool { boxKinds.contains(kind) }
}

extension ShapeDefinition {
    /// Whether the kind's shapes have a box.
    fileprivate static var hasBox: Bool { Props.self is any BoxShapeProps.Type }
}

/// The file as a run reads it: as its maker took it up.
struct FormulaFile {
    let reader: QueryReader
    let today: FormulaDay
    /// How many shapes it holds.
    let size: Int

    var topology: TopologySnapshot { reader.topology }
}

#if DEBUG
/// How much has been worked out (debug builds).
public struct FormulaWork: Equatable, Sendable {
    /// Formulas worked out to the end; lists of shapes asked for, and how many that go by every shape were asked again of them
    /// all; shapes read off the file.
    public var formulas = 0
    public var lists = 0
    public var wholeLists = 0
    public var shapes = 0

    mutating func add(_ other: FormulaWork) {
        formulas += other.formulas
        lists += other.lists
        wholeLists += other.wholeLists
        shapes += other.shapes
    }
}
#endif

final class FormulaGraph {
    let rules: FormulaRules
    let evaluator: FormulaEvaluator
    /// Whether it keeps every formula of the file up to date, or only what it is asked for.
    let keepsAll: Bool
    /// The file, while a run lasts: kept longer, it would make each commit copy what it changes.
    var file: FormulaFile!

    // MARK: Tables

    var nodes = Table<Node>()
    var shapes = Table<KnownShape>()
    var slots = Table<Slot>()
    var cells = Table<Cell>()
    var formulas = Table<KnownFormula>()
    var texts = Table<KnownText>()
    var keys = Table<KnownKey>()
    var lists = Table<KnownList>()
    var queries = Table<KnownQuery>()
    var rows = Table<KnownRow>()
    var names = Table<KnownName>()
    var checks = Table<KnownCheck>()

    private var shapeRefs: [ShapeID: ShapeRef] = [:]
    private(set) var slotRefs: [String: SlotRef] = [:]
    private var textRefs: [FormulaText: TextRef] = [:]
    private var keyRefs: [FormulaNamesKey: KeyRef] = [:]
    var listRefs: [KnownList.Key: ListRef] = [:]
    var queryRefs: [KnownQuery.Key: QueryRef] = [:]
    var rowRefs: [FormulaNames.Row: RowRef] = [:]
    var nameRefs: [KnownName.Key: NameRef] = [:]
    private var checkRefs: [KnownCheck.Key: CheckRef] = [:]
    /// The parts of formulas that are the same for every shape that reads them, by what they say and the one shape they read, if any.
    private var parts: [Part: NodeRef] = [:]
    private struct Part: Hashable {
        let text: TextRef
        let shape: ShapeRef?
    }
    private(set) var todayNode: NodeRef?
    /// The day the last run was in.
    var dayRead: FormulaDay?
    /// The keys of the shapes that give names, in the order it was told them; nil until it is.
    var givers: [KeyRef]?
    /// The names the file has; nil until something asks for one, and again once what its givers give has changed.
    var fileNames: FileNames?
    /// The keys whose givers give a formula and gave none, whose shapes there was nothing to read for and are still to be found.
    var unsought: Set<KeyRef> = []
    /// The queries that name a shape, by the shape; those that can't be asked, which a shape that comes or another type of edge may
    /// change; and those with a word that reads facts of the file beside shapes.
    var queriesNaming: [ShapeID: RefSet<KnownQuery>] = [:]
    var refused = RefSet<KnownQuery>()
    var factual = RefSet<KnownQuery>()
    /// Who is called what some query looks shapes up by, and what each of those shapes is called.
    var titles: [String: KnownTitle] = [:]
    var titled: [ShapeID: String] = [:]
    /// The lists that went by every shape, or too many to say which; and those that go by where shapes are on their board.
    var wide = RefSet<KnownList>()
    var roaming = RefSet<KnownList>()

    // MARK: What is to be done

    /// Counted up with each run.
    var revision: Int32 = 1
    /// What has changed that nothing has been done about yet.
    var inbox = FormulaChange()
    /// Shapes to read again, shapes whose own names are to be looked at again, lists to ask again, titles and names to look up again,
    /// and nodes that came out different, whose readers are still to be marked.
    private(set) var unread: [ShapeRef] = []
    var unnamed: Set<ShapeID> = []
    var unasked: [ListRef] = []
    var unsettled: [NodeRef] = []
    var spreading: [NodeRef] = []
    /// What is marked and is to be worked out whoever asks, in the order it was marked.
    var wanted: [NodeRef] = []
    /// What only the main actor can say that something waits for.
    var questions = FormulaQuestions()
    /// The workings somebody waits for, and those worked out, by who asked.
    var asks: [Asked] = []
    var told: [Int: FormulaTold] = [:]
    /// The shapes whose answers, and the givers whose formulas' slips, are not what `takeFindings` last gave.
    var moved = RefSet<KnownShape>()
    var movedKeys = RefSet<KnownKey>()

    // MARK: The run in hand

    var limit = RunLimit.none
    var pause: Pause?
    var steps: [Step] = []
    var opened: [Opened] = []
    var lastMet = 0
    var reading = Reading()
    var lastReading = 0
    /// Whether what is worked out is for somebody to see, so that it may be worded by more than it read.
    var isExplaining = false
    private var lastComparison = 0
    var lastGathering = 0
    /// Nodes nothing has read yet, and those the last reader of which let them go: any that nothing reads once a run has nothing left
    /// to do is let go of then.
    private var unreadNodes: [NodeRef] = []
    /// Nodes let go of, and what each was: their rows are given back once nothing names them.
    private var leaving: [(node: NodeRef, role: Node.Role)] = []

    #if DEBUG
    var work = FormulaWork()
    #endif

    init(rules: FormulaRules, keepsAll: Bool) {
        self.rules = rules
        self.keepsAll = keepsAll
        evaluator = FormulaEvaluator(functions: rules.functions)
    }

    /// Whether something is still to be done.
    var isLeft: Bool {
        !inbox.isEmpty || !unsought.isEmpty || !unread.isEmpty || !unnamed.isEmpty || !unasked.isEmpty || !unsettled.isEmpty || !spreading.isEmpty
            || !wanted.isEmpty || !asks.isEmpty
    }

    // MARK: Finding rows

    /// The row of a shape, known from now on.
    func shape(_ id: ShapeID) -> ShapeRef {
        if let ref = shapeRefs[id] { return ref }
        let ref = shapes.add(KnownShape(id: id))
        shapeRefs[id] = ref
        return ref
    }

    /// The row of a shape the graph has come by; nil for one it hasn't.
    func known(_ id: ShapeID) -> ShapeRef? { shapeRefs[id] }

    /// The row of a key the graph has come by.
    func known(_ key: FormulaNamesKey) -> KeyRef? { keyRefs[key] }

    func slot(_ name: String) -> SlotRef {
        if let ref = slotRefs[name] { return ref }
        let ref = slots.add(Slot(name: name))
        slotRefs[name] = ref
        return ref
    }

    func text(_ formula: FormulaText) -> TextRef {
        if let ref = textRefs[formula] { return ref }
        let tree: Result<FormulaTree, FormulaProblem>
        do throws(FormulaProblem) { tree = .success(try FormulaTree(reading: formula.text)) } catch { tree = .failure(error) }
        let ref = texts.add(KnownText(formula: formula, tree: tree))
        textRefs[formula] = ref
        return ref
    }

    func key(_ key: FormulaNamesKey) -> KeyRef {
        if let ref = keyRefs[key] { return ref }
        let ref = keys.add(KnownKey(key: key))
        keyRefs[key] = ref
        return ref
    }

    /// Notes that a shape is to be read again.
    func readAgain(_ shape: ShapeRef) {
        guard !shapes[shape].isUnread else { return }
        shapes[shape].isUnread = true
        unread.append(shape)
    }

    /// The next shape to be read again, taken off those that are.
    func nextToRead() -> ShapeRef? {
        guard let shape = unread.popLast() else { return nil }
        shapes[shape].isUnread = false
        return shape
    }

    /// The cell of a shape's slot, if there is one.
    func existingCell(_ shape: ShapeRef, _ slot: SlotRef) -> CellRef? {
        shapes[shape].cells.first { cells[$0].slot == slot }
    }

    // MARK: Finding nodes

    func subjectNode(_ shape: ShapeRef) -> NodeRef {
        if let node = shapes[shape].subject { return node }
        let node = settledNode(.subject(shape))
        shapes[shape].subject = node
        return node
    }

    func namesNode(_ key: KeyRef) -> NodeRef {
        if let node = keys[key].node { return node }
        let node = settledNode(.names(key))
        keys[key].node = node
        return node
    }

    func todayNodeNow() -> NodeRef {
        if let todayNode { return todayNode }
        let node = settledNode(.today)
        todayNode = node
        return node
    }

    /// A part of a formula that is the same for every shape that reads it, as a formula of its own for `shape`, or for none.
    func partNode(_ text: TextRef, of shape: ShapeRef? = nil) -> NodeRef {
        let part = Part(text: text, shape: shape)
        if let node = parts[part] { return node }
        let formula = addFormula(text, cell: nil, source: .own)
        formulas[formula].asOf = shape
        let node = formulas[formula].node
        parts[part] = node
        unreadNodes.append(node)
        return node
    }

    /// What is wrong with a formula for the shapes of a key, whichever of them is asked.
    func checkNode(_ text: TextRef, for key: KeyRef) -> NodeRef {
        let known = KnownCheck.Key(key: key, text: text)
        if let ref = checkRefs[known] { return checks[ref].node }
        let ref = checks.next
        let node = addNode(.check(ref))
        checks.add(KnownCheck(key: known, node: node))
        checkRefs[known] = ref
        return node
    }

    /// A node kept only for as long as something reads it.
    func addNode(_ role: Node.Role) -> NodeRef {
        let node = nodes.add(Node(role))
        unreadNodes.append(node)
        return node
    }

    /// A node that is read off the file, and is right as it is made.
    private func settledNode(_ role: Node.Role) -> NodeRef {
        var node = Node(role)
        node.mark = .settled
        node.changedAt = revision
        node.checkedAt = revision
        return nodes.add(node)
    }

    func addFormula(_ text: TextRef, cell: CellRef?, source: FormulaSource) -> FormulaRef {
        let formula = formulas.next
        let node = nodes.add(Node(.formula(formula)))
        return formulas.add(KnownFormula(text: text, cell: cell, source: source, node: node))
    }

    // MARK: Marking

    /// A node came out different: what reads it is to be marked.
    func changed(_ node: NodeRef) {
        nodes[node].changedAt = revision
        if !nodes[node].readers.isEmpty { spreading.append(node) }
    }

    /// A node is to be worked out, whatever it read: what it is come to from is another thing than it was.
    func outdate(_ node: NodeRef) {
        guard nodes[node].mark != .stale else { return }
        let wasSettled = nodes[node].mark == .settled
        nodes[node].mark = .stale
        if wasSettled {
            want(node)
            if !nodes[node].readers.isEmpty { spreading.append(node) }
        }
    }

    /// Puts a marked node among what is worked out whoever asks: each formula that fills a slot, and the check of each a giver has.
    /// Any other is worked out for what reads it. Where nothing is worked out but what is asked for, its answer may have moved.
    func want(_ node: NodeRef) {
        switch nodes[node].role {
        case .formula(let formula):
            guard let cell = formulas[formula].cell else { return }
            if keepsAll { wanted.append(node) } else { moved.insert(cells[cell].shape) }
        case .check(let check):
            guard keys[checks[check].key.key].isGiver else { return }
            if keepsAll { wanted.append(node) } else { movedKeys.insert(checks[check].key.key) }
        case .cell, .subject, .names, .list, .title, .somewhere, .today, .gone: break
        }
    }

    /// Keeps what something read in place of what it read before, and itself among the readers of each.
    func keep(_ reads: [NodeRef], of node: NodeRef) {
        let before = nodes[node].reads
        guard before != reads else { return }
        lastComparison += 2
        let was = lastComparison - 1, stays = lastComparison
        for read in before { nodes[read].comparedIn = was }
        for read in reads {
            if nodes[read].comparedIn != was { nodes[read].readers.insert(node) }
            nodes[read].comparedIn = stays
        }
        for read in before where nodes[read].comparedIn == was {
            nodes[read].readers.remove(node)
            if nodes[read].readers.isEmpty { unreadNodes.append(read) }
        }
        nodes[node].reads = reads
    }

    // MARK: Letting go

    /// Lets go of what is kept only to be read and that nothing reads any more: a list no formula goes through is not asked again
    /// with every change.
    func letGoOfUnread() {
        while let node = unreadNodes.popLast() {
            guard nodes[node].readers.isEmpty else { continue }
            switch nodes[node].role {
            case .list(let list): forget(list)
            case .title(let shape): shapes[shape].title = nil
            case .somewhere(let name): nameRefs[names[name].key] = nil
            case .check(let check):
                // A giver's formulas are checked whether or not any shape has them.
                let known = checks[check].key
                guard !keys[known.key].isGiver || !keys[known.key].given.contains(where: { $0.text == known.text }) else { continue }
                checkRefs[known] = nil
            case .formula(let formula):
                // A formula that fills a slot is kept for its answer.
                guard formulas[formula].cell == nil else { continue }
                parts[Part(text: formulas[formula].text, shape: formulas[formula].asOf)] = nil
            case .cell, .subject, .names, .today, .gone: continue
            }
            letGo(node)
        }
        giveBackRows()
    }

    /// Gives back the rows of what was let go of, for what comes next: a formula edited time after time on ten thousand shapes would
    /// otherwise leave its lists behind on each of them. Only once nothing is left to be done, which may go by one of them.
    private func giveBackRows() {
        assert(!isLeft)
        leaving.removeAll { node, role in
            // A cell has read one until it is worked out again.
            guard nodes[node].readers.isEmpty else { return false }
            switch role {
            case .list(let list): lists.giveBack(list)
            case .somewhere(let name): names.giveBack(name)
            case .check(let check): checks.giveBack(check)
            case .formula(let formula): formulas.giveBack(formula)
            case .title, .cell, .subject, .names, .today, .gone: break
            }
            nodes.giveBack(node)
            return true
        }
    }

    /// A formula a giver no longer has: its check goes, if no shape's formula reads it.
    func letGoOfCheck(_ text: TextRef, for key: KeyRef) {
        if let check = checkRefs[KnownCheck.Key(key: key, text: text)] { unreadNodes.append(checks[check].node) }
    }

    /// A node that is of nothing any more, and nothing leads to.
    func letGo(_ node: NodeRef) {
        leaving.append((node, nodes[node].role))
        keep([], of: node)
        nodes[node].role = .gone
        nodes[node].mark = .settled
        nodes[node].outcome = .blank
    }
}
