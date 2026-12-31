import AppKit
import Canvas
import CanvasRPC
import Queries
import Topology

/// What every formula of the file came to (`editor.formulas`), kept as the board changes and never saved. A commit works out again
/// only what it changed: up to a millisecond of that at once, the rest off the main actor, with the last answers standing until
/// the new ones land. In an editor where nothing can land later (`editor.answersAtOnce`: a picture, a rehearsal) an answer is
/// worked out as it is asked for, with what it needs and nothing else.
///
/// Here is what plugins ask and are told, and what the service keeps. How it hears the file, runs the graph and lands what came of
/// it is in `FormulaIndex+Runs.swift`, and what a formula on its own comes to in `FormulaIndex+Workings.swift`.
@MainActor
public final class FormulaIndex {
    /// Nil once it has gone: whoever waits for a working holds the service longer.
    private(set) weak var editor: CanvasEditor?
    /// Whether an answer is worked out as it is asked for, nothing landing later (`CanvasEditor.answersAtOnce`).
    let answersAtOnce: Bool
    /// Whether a run of the engine is under way: where answers are worked out as they are asked for, whatever is asked of it then finds none.
    public var isRunning: Bool { graph == nil }
    let rules: FormulaRules
    /// The day `today` says in a formula.
    public let today: @MainActor () -> FormulaDay

    private var names: [FormulaNamesKey: FormulaNames] = [:]
    /// The names made before they were said to have changed, to be told apart from what they are now.
    private var namesBefore: [FormulaNamesKey: FormulaNames] = [:]
    private var everybodys: [FormulaNames]?
    /// Whether the graph has still to be told what the names are, and who gives them.
    private(set) var hasNewNames = true

    /// The answers that have landed; and the last of shapes that have gone, until the graph has it that they have: one brought back
    /// before that (a deletion undone) is as it was to the graph, which has nothing to say of it.
    var shown: [ShapeID: ShapeAnswers] = [:]
    var gone: [ShapeID: ShapeAnswers] = [:]
    /// What is wrong with givers' formulas, by slot: what could be told before any shape was asked, and what working them out on
    /// their shapes found.
    var slips: [ShapeID: [String: FormulaProblem]] = [:]
    var slipsFound: [GiverSlot: [ShapeID: FormulaProblem]] = [:]
    var listeners: [@MainActor (FormulaAnswersChange) -> Void] = []

    struct GiverSlot: Hashable {
        let giver: ShapeID
        let slot: String
    }

    /// What has changed with no answer landing, still to be told: something typed over an answer, a shape brought back, one renamed
    /// that others say they wait for.
    var untold: [ShapeID: Set<String>] = [:]
    /// The shapes that others' answers name, what each was called when they were told, and whose answers those are.
    var named: [ShapeID: Named] = [:]

    struct Named {
        var title: String
        var by: Set<ShapeID> = []
    }

    /// What has been worked out and has not landed, the newest for each shape, and the order it lands in.
    var landing: [ShapeID: ShapeAnswers] = [:]
    var landingOrder: ArraySlice<ShapeID> = []
    var isLanding = false
    /// What was last told of whether anything is being worked out.
    var hasToldSettled = true

    /// The graph; nil while a run has it.
    var graph: FormulaGraph?
    var away: Task<Void, Never>?
    /// What has changed since the graph last took anything in.
    var inbox = FormulaChange()
    /// The facts its queries' words took, to see whether one has moved.
    var facts = QueryFactsRead()
    /// The names the file has, where they were read here, until it changes.
    var fileNamesRead: FileNames?
    /// The shapes by what they are called, as somebody last asked, and the shapes written since.
    var calledRead: CalledShapes?
    var calledWritten: Set<ShapeID> = []
    /// The file as it was last taken up where answers are worked out as they are asked for, until it changes.
    var fileAtOnce: FormulaFile?
    /// How long the last run off the main actor took of its threads, in nanoseconds; and the wait for a rest before the next.
    var lastAway: UInt64 = 0
    var rest: ScheduledTask?
    var isGoing = false

    /// The workings somebody waits for, those the graph has not been told of, and how many have been asked.
    var waiting: [Int: (asker: FormulaAsker, place: Int)] = [:]
    var asks: [FormulaGraph.Asked] = []
    var lastAsk = 0

    var following: TopologyFollowing?
    var settling: SettleSource?
    var observers: [(NotificationCenter, any NSObjectProtocol)] = []

    #if DEBUG
    /// How many times a key's names have been asked of the plugin that gives them, and how many times it said they may have
    /// changed (debug builds): tests hold the first to once for each key and the second to the commits that change names.
    public private(set) var namesMade = 0
    public private(set) var namesChangesTold = 0
    /// How much has been worked out (debug builds): tests hold a commit to what it changed.
    public internal(set) var work = FormulaWork()
    /// How many rows what it keeps takes, those kept for what comes next among them (debug builds); nil while a run is away.
    public var rowsKept: Int? { graph.map { $0.nodes.count + $0.lists.count + $0.formulas.count + $0.names.count + $0.checks.count } }
    /// How many times a run may go on before it stops, as if its time were up (debug builds): tests cut runs short anywhere and
    /// hold the answers to be the same. Nil lets one be.
    public var cutsRuns: (@MainActor () -> Int?)?
    #endif

    init(editor: CanvasEditor, today: @escaping @MainActor () -> FormulaDay) {
        self.editor = editor
        self.today = today
        answersAtOnce = editor.answersAtOnce
        rules = FormulaRules(registry: editor.registry)
        graph = FormulaGraph(rules: rules, keepsAll: !answersAtOnce)
        inbox.isWholeFile = true
        start(in: editor)
    }

    isolated deinit {
        for (center, observer) in observers { center.removeObserver(observer) }
        away?.cancel()
        rest?.cancel()
        following?.cancel()
        settling?.cancel()
        tellNobodyLeft()
    }

    // MARK: Names

    /// What shapes with this key answer to: made once for each key, and again once the plugin has said they may have changed. Nil
    /// without a plugin that gives names.
    public func names(for key: FormulaNamesKey) -> FormulaNames? {
        if let kept = names[key] { return kept }
        guard let naming = rules.naming, let editor else { return nil }
        #if DEBUG
        namesMade += 1
        #endif
        var made = naming.names(key, editor).checking(rules.checking.flatMap { $0.checks(key, editor) })
        if let before = namesBefore[key], before == made { made = before }
        names[key] = made
        return made
    }

    /// The key a shape's names are kept under; nil for a shape no formula fills anything on.
    public func key(of record: AnyShapeRecord) -> FormulaNamesKey? { rules.naming?.key(record) }

    /// What is typed on a shape under a key; nil for nothing.
    public func typed(_ key: String, on record: AnyShapeRecord) -> JSONValue? { rules.naming?.typed(record, key) }

    /// The property a slot fills on a kind's shapes, where a formula may: `$color`, or one of a property's many (`$pick:a`).
    /// Nil for a value people name, and for a property the kind doesn't take.
    public func target(_ slot: String, of kind: ShapeKind) -> (any FormulaTarget)? { rules.target(slot, of: kind) }

    /// What a shape says itself in a slot, as a formula reads it, whatever formulas say: what is typed under a value's key, the color
    /// it was given by hand for `$color`. Nil for nothing, and for what it says that no board keeps (`value(in:on:)`).
    public func held(in slot: String, on record: AnyShapeRecord) -> FormulaValue? {
        let value = if let target = rules.target(slot, of: record.kind) { target.typed(on: record) } else { typed(slot, on: record).map { FormulaValue($0) } }
        return value?.isBlank == false ? value : nil
    }

    /// What a shape shows in a slot, as a formula reads it: what it says itself, else what a formula came to, else what is said of it that
    /// no board keeps. Nil where none says anything: nothing fills it, or what does has trouble or no answer yet.
    public func value(in slot: String, on record: AnyShapeRecord) -> FormulaValue? {
        if let value = held(in: slot, on: record) ?? answer(of: record.id, slot)?.value { return value }
        guard rules.live.value(slot, of: record.kind) != nil, sources(of: record.id)[slot] == nil,
              case .value(let value)? = rules.live.answer(slot, of: record, editor?.queries?.live(of: record)), !value.isBlank else { return nil }
        return value
    }

    /// The keys something is typed under on a shape, in the order its rows have.
    public func typedKeys(of record: AnyShapeRecord) -> [String] { rules.naming?.typedKeys(record) ?? [] }

    /// What the givers give may have changed with no commit naming the shapes that take it (a type's field, a relationship), or a
    /// shape gives names that gave none: said by the plugin that gives them, once it has the change.
    public func namesDidChange() {
        #if DEBUG
        namesChangesTold += 1
        #endif
        namesBefore.merge(names) { before, _ in before }
        names = [:]
        everybodys = nil
        fileNamesRead = nil
        hasNewNames = true
        goOnceSettled()
    }

    /// Puts the names that are not what they were among what has changed, and who gives names.
    func takeNames() {
        guard hasNewNames else { return }
        hasNewNames = false
        for (key, before) in namesBefore {
            if let now = names(for: key), now !== before { inbox.names[key] = now }
        }
        namesBefore = [:]
        takeGivers(into: &inbox)
    }

    /// What a key's names are now, for the graph, which asked: what they were before is no longer what it has.
    func tellNames(of key: FormulaNamesKey) -> FormulaNames? {
        namesBefore[key] = nil
        return names(for: key)
    }

    /// Puts who gives names, and what each gives by itself, into a change.
    func takeGivers(into change: inout FormulaChange) {
        let givers = givers()
        for key in givers.map({ FormulaNamesKey([$0]) }) { change.names[key] = names(for: key) }
        change.givers = givers
    }

    /// Every giver of the file.
    private func givers() -> [ShapeID] { editor.flatMap { rules.naming?.givers($0) } ?? [] }

    /// What each giver of the file gives by itself, until some of it has changed.
    var everybodysNames: [FormulaNames] {
        if let kept = everybodys { return kept }
        let made = givers().compactMap { names(for: FormulaNamesKey([$0])) }
        everybodys = made
        return made
    }

    /// The names the file has: as the graph has them where it has nothing to take in, else read off the file, once until it changes.
    var fileNames: FileNames? {
        if inbox.isEmpty, !hasNewNames, let graph, graph.inbox.isEmpty, graph.unnamed.isEmpty, let names = graph.fileNames { return names }
        if fileNamesRead == nil, let file {
            fileNamesRead = FileNames(of: file, givers: everybodysNames, naming: rules.naming, live: rules.live) { names(for: $0) }
        }
        return fileNamesRead
    }

    // MARK: Answers

    /// What the formula that shows in a slot came to on a shape. Nil where none does (nothing fills the slot, or a typed value
    /// stands over what would), and until a first answer comes.
    public func answer(of shape: ShapeID, _ slot: String) -> FormulaAnswer? {
        guard let slot = kept(shape)?.slots[slot], let showing = slot.showing else { return nil }
        return answer(slot.layers[showing])
    }

    /// What one giver's formula, or the shape's own, came to in a slot, whatever shows there: how a check's answer is asked for
    /// (`FormulaNames.Check`), since two givers may check by the same slot. Nil where that formula fills nothing there, and until its
    /// first answer comes.
    public func answer(of shape: ShapeID, _ slot: String, from source: FormulaSource) -> FormulaAnswer? {
        kept(shape)?.slots[slot]?.layers.first { $0.source == source }.flatMap(answer)
    }

    /// Every slot of a shape a formula shows in that has an answer.
    public func answers(of shape: ShapeID) -> [String: FormulaAnswer] {
        guard let kept = kept(shape) else { return [:] }
        return kept.slots.compactMapValues { slot in slot.showing.flatMap { answer(slot.layers[$0]) } }
    }

    /// What each formula that stands on a shape came to, by slot, for who says what is wrong with one: the one that shows, and of a check
    /// each giver's, since two types may check by one slot.
    public func standing(on shape: ShapeID) -> [(slot: String, answer: FormulaAnswer)] {
        guard let kept = kept(shape) else { return [] }
        return kept.slots.flatMap { name, slot in
            (slot.isCheck ? slot.layers : slot.showing.map { [slot.layers[$0]] } ?? []).compactMap { layer in answer(layer).map { (name, $0) } }
        }
    }

    /// Every answer of the file, to be read off the main actor: O(1) to take, sharing the table until answers land. Where answers are
    /// worked out as they are asked for, none.
    public var table: FormulaAnswerTable { FormulaAnswerTable(shown: shown) }

    /// What every shape of the file holds in its values, to be read off the main actor: as cheap to take as `table`.
    public var values: FormulaValues { FormulaValues(rules: rules, table: table) }

    /// The answers that stand under what a slot shows, nearest first: the shape's own formula's and its giver's under a typed value,
    /// the giver's under the shape's own.
    public func covered(of shape: ShapeID, _ slot: String) -> [FormulaAnswer] {
        guard let slot = kept(shape)?.slots[slot] else { return [] }
        return slot.covered.compactMap(answer)
    }

    /// The slots formulas fill on a shape, and whose formula shows in each: answered or not.
    public func sources(of shape: ShapeID) -> [String: FormulaSource] {
        guard let kept = kept(shape) else { return [:] }
        return kept.slots.compactMapValues { slot in slot.showing.map { slot.layers[$0].source } }
    }

    /// The shapes a giver's formula shows in a slot of: not one that says something of its own there. A look at every answer of the
    /// file, for somebody who asks and never for a frame; nothing where answers are worked out as they are asked for.
    public func shapes(filledBy giver: ShapeID, _ slot: String) -> Set<ShapeID> {
        Set(shown.compactMap { shape, answers in
            answers.slots[slot].flatMap { slot in slot.showing.map { slot.layers[$0].source } } == .giver(giver) ? shape : nil
        })
    }

    /// The slip of a giver's formula, which each of its shapes waits for: what can be told before any shape is asked, else the first
    /// that working it out on them found (where nothing lands later, on those whose answers have been asked for). It is of the
    /// formula as it is kept; `shown(_:of:for:)` says it of the formula as it is read. Nil for none.
    public func problem(ofGiver giver: ShapeID, _ slot: String) -> FormulaProblem? {
        if let told = answersAtOnce ? slipWorkedOut(of: giver, slot) : slips[giver]?[slot] { return told }
        // Whichever shape it was found on first, the same one says it.
        return slipsFound[GiverSlot(giver: giver, slot: slot)]?.min { $0.key.rawValue.uuidString < $1.key.rawValue.uuidString }?.value
    }

    /// Calls `body` as answers land, the slips of givers' formulas among them. A service says what it shows over again, or redraws;
    /// nobody writes to the document here: it may be called while a commit is delivered.
    public func onChange(_ body: @escaping @MainActor (FormulaAnswersChange) -> Void) { listeners.append(body) }

    private func answer(_ layer: ShapeAnswers.Layer) -> FormulaAnswer? {
        layer.outcome.map { FormulaAnswer($0.said(title), source: layer.source, emptyRow: $0.emptyRow) }
    }

    /// What a shape's formulas came to: as it last landed, or worked out now where nothing lands.
    private func kept(_ shape: ShapeID) -> ShapeAnswers? { answersAtOnce ? workedOut(shape) : shown[shape] }

    /// What a shape is called in a sentence about another. Whoever asks for an answer is told when it moves (`onChange`), and not
    /// of every change to the board.
    func title(of shape: ShapeID) -> String {
        editor?.withoutObservingDocument {
            if let title = editor?.queries?.title(of: shape) { return title }
            guard let editor, let record = editor.shape(inFile: shape) else { return nil }
            return "An untitled \(editor.registry.label(of: record.kind).name.lowercased())"
        } ?? "A shape"
    }

    /// The file as it is now.
    var file: CanvasFile? { editor?.withoutObservingDocument { editor?.file } }
}

extension CanvasEditor {
    /// What every formula of the file came to; nil without `FormulasPlugin`.
    public var formulas: FormulaIndex? { service(FormulaIndex.self) }
}
