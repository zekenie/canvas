import Canvas
import CanvasRPC
import Foundation
import FuzzyMatching
import QueryLanguage
import Topology

// Evaluation: a plan answered over a snapshot, a set at a time, on whatever thread runs it. Each node
// is worked out once into the set of shapes it matches among the candidates its compound has narrowed
// to so far (what it matches among every shape is kept, by node, for the query); nothing recurses
// per candidate. A compound's nodes run in the plan's order, cheapest first, and one that starts
// from nothing of its own but has a one-step edge word with few anchors starts from their edges.
// Every construct costs what it touches: the shapes it tests, an anchor's degree, a traversal's
// reach.
//
// Nothing here waits. What only the main actor can say (a derived name, a word's `onMain`, a word's
// `problems`) is looked up among what it has been told; what is missing is noted, all that one step
// needs at once, and the evaluation stops (`EvaluationStop.needsMain`). A driver answers it, off the
// main actor by awaiting the main actor in slices (`MainFacts`), one at a time (`drive`), on it at
// once (`driveNow`), and runs the evaluation again from the start over what it kept: a node matched
// among every shape is not matched again, a name, verdict or problem told is not asked again, and
// what a request of a batch or a step of a reach finished is not done again. Everything else, the
// rows and their order too, is worked out here, and freed here.

/// One query's answer, worked out over a snapshot handed to it whole: made, run and let go of in one
/// task (or one turn of the main actor), so the snapshot, and everything read from it, is freed there.
/// Not `Sendable`: it lives in that one place.
final class Evaluation {
    /// A shape the query ranges over, the board it's on, and what queries know of its kind.
    struct Entry {
        let record: AnyShapeRecord
        let board: BoardID
        let kind: KindFacts
    }

    /// The shapes a node is tested on: every shape the query ranges over, or some of them.
    enum Candidates {
        case all
        case only(Set<ShapeID>)
    }

    /// What an evaluation cost and did, for `QueryState`'s timings and debug counters.
    struct Stats: Sendable {
        /// Thread CPU off the main actor, in nanoseconds: every stretch between slices.
        var offMain: UInt64 = 0
        /// Records whose properties were written as JSON (`propertiesJSON`), once each per query.
        var recordsEncoded = 0
        /// Walks of every shape the query ranges over (at most one per query).
        var universeWalks = 0
        /// Compounds that started from their anchors' edges.
        var seeded = 0
        /// Compounds that started from what the places a containment word names hold.
        var seededFromPlaces = 0
        /// Steps a reach evaluated, one for each shape it stepped from.
        var reachSteps = 0
        /// Derived names the main actor told it.
        var derivedNames = 0
    }

    /// What queries know of a kind, looked up once per kind.
    final class KindFacts {
        let names: QueryNameSource
        let label: String
        /// What an untitled one's board is called; nil for a kind that holds none (an untitled
        /// container is called by its label).
        let boardName: String?
        /// Its attributes but its name: what a row lists and `:contains` reads.
        let readable: [QueryVocabulary.AttributeEntry]
        /// Those of them that aren't read as they are kept.
        let readings: [QueryReading]
        /// What its shapes' live values are read from, and what those are called; nil for a kind that has none.
        let live: TakenLive?
        let liveNames: Set<String>

        init(_ entry: QueryVocabulary.KindEntry, live: TakenLive?) {
            names = entry.names
            label = entry.label
            boardName = entry.boardName
            readable = entry.attributes.filter { !$0.isName }
            readings = entry.attributes.compactMap(\.reading)
            self.live = live
            liveNames = live.map { Set($0.source.values.map(\.name)) } ?? []
        }
    }

    /// Every shape the query ranges over, in file order: its id and its entry by place in that
    /// order, and each id's place.
    private struct Universe {
        var order: [ShapeID] = []
        var entries: [Entry] = []
        var position: [ShapeID: Int] = [:]

        func entry(_ id: ShapeID) -> Entry? { position[id].map { entries[$0] } }
    }

    /// Every name in the query's range: each name's shapes in file order, and each name once, in
    /// file order (for "did you mean").
    struct TitleIndex {
        /// A name's shapes: most names are one shape's, which is kept without a list.
        enum Shapes {
            case none
            case one(ShapeID)
            case many([ShapeID])

            mutating func add(_ id: ShapeID) {
                switch self {
                case .none: self = .one(id)
                case .one(let first): self = .many([first, id])
                case .many(var ids):
                    self = .none
                    ids.append(id)
                    self = .many(ids)
                }
            }

            var ids: [ShapeID] {
                switch self {
                case .none: []
                case .one(let id): [id]
                case .many(let ids): ids
                }
            }
        }

        private(set) var byName: [String: Shapes] = [:]
        private(set) var names: [String] = []

        /// The shapes named `name`, in file order; nil for a name no shape has.
        func shapes(named name: String) -> [ShapeID]? { byName[name]?.ids }

        /// Whether more than one shape has the name.
        func isShared(_ name: String) -> Bool {
            if case .many? = byName[name] { true } else { false }
        }

        mutating func add(_ name: String, _ id: ShapeID) {
            let known = byName.count
            byName[name, default: .none].add(id)
            if byName.count > known { names.append(name) }
        }
    }

    /// A plan, as a batch tells it from another by its text, asked in one edge view.
    struct SharedPlan: Hashable {
        let text: String
        let view: EdgeView
    }

    /// A name tested for with `=` that matched nothing: warned about if it's no shape's. Told once, however
    /// many times the node that matched nothing is worked out.
    private struct EmptyNameTest: Hashable {
        let name: String
        let ignoringCase: Bool
    }

    private(set) var snapshot: QuerySnapshot
    let vocabulary: QueryVocabulary
    let facts: MainFacts
    private(set) var stats = Stats()

    private let kinds: [ShapeKind: KindFacts]
    /// Every shape the query ranges over, once walked.
    private var walked: Universe?
    private var everyShape: Set<ShapeID>?
    /// Shapes looked up without the universe: nil for one outside it.
    private var looked: [ShapeID: Entry?] = [:]
    /// What each node and list matched among every shape. Per request in a batch: a plan is the
    /// text's alone, and `scope` is the request's, so what `:scope` matched is not another's. In a
    /// batch it holds only what mentions a word bound per request (`PlanNode.mentionsScope`); the rest
    /// is `shared`.
    var sets: [PlanNodeID: Set<ShapeID>] = [:]
    /// What the nodes and lists that mention no word bound per request matched among every shape, for
    /// each plan of a batch in each edge view other than the request's being answered: the same for
    /// every request of that plan and view.
    var shared: [SharedPlan: [PlanNodeID: Set<ShapeID>]] = [:]
    /// The same for the plan and view of the request being answered in a batch, taken out of `shared`
    /// for its time; nil where nothing is shared.
    var sharing: [PlanNodeID: Set<ShapeID>]?
    /// The shape the request being answered is bound to, or one of its rows (`QueryMatchRequest.scope`,
    /// the place a reach steps from): what `:scope`, `:scope-start` and `:scope-end` name. Nil for an
    /// answer of `run`, which binds nothing.
    var scope: PartAddress?
    /// Whether the edges at the rows read with the scope's shape are followed from it, as `LayeredWalk`
    /// has it: for a place a reach steps from, the walk says; for any other scope they are.
    private var readRows = true
    /// Where the edges at `:scope` come in, while an answer goes by it (a reach's step, a request that
    /// `findsParts`): each place an edge word anchored there leads to. Nil for any other answer, which
    /// notes nothing.
    private var arrivals: LayeredWalk.Steps?
    /// Whether each row an edge was found at stands alone, by its shape.
    private var alone: [PartAddress: Bool] = [:]
    /// The edges at each row of the shapes a walk stepped from a row of, read once for all of a shape's rows
    /// (`edges(around:_:types:)`).
    var edgesByRow: [RowEdges: [PartID?: [Edge]]] = [:]
    /// Each file relation's shapes by those they're related to (`reversed`), by word.
    private var reversedRelations: [String: [ShapeID: [ShapeID]]] = [:]
    /// Names read, named or derived: nil for none.
    private var names: [ShapeID: String?] = [:]
    /// The answers of the requests of the batch `reaches` has finished.
    private var reachAnswers: [Result<QueryReach, QueryError>] = []
    /// The reach being walked.
    private var reaching: ReachProgress?
    /// Whether the standing query's ask went to the whole file, and was escalated to it (`wholeFile`): nil before it has.
    private var askedWhole: Bool?
    /// The answers of the requests of the batch `admitted` has finished.
    private var admittedAnswers: [Result<QueryMatches, QueryError>] = []
    /// The texts whose titles and ids have been checked: a batch's, a reader's.
    var namesChecked: Set<String> = []
    /// The shapes that keep a text a reader is asked from being refused, by text (`witnesses(of:)`).
    var witnesses: [String: [ShapeID]] = [:]
    /// The request being answered has been started: what it has matched is kept.
    private var answering = false
    /// What the main actor said of each word's verdicts, by word and shape.
    private var told: [String: [ShapeID: Bool]] = [:]
    /// What it said is the matter with shapes, by the words asked.
    private var problemsTold: [[String]: [ShapeID: [ShapeProblem]]] = [:]
    /// What the step that stopped needs of the main actor, asked before the evaluation runs again.
    var asking: [MainAsk] = []
    /// The words a plan uses that no one has prepared yet (a word with a text, prepared when a plan with it is asked), for the
    /// main actor to prepare before the evaluation runs again.
    var unprepared: Set<String> = []
    /// The facts each word and text format took, with the revisions they had, by the key a plan keeps it under.
    var wordFacts: [String: [ObjectIdentifier: Int?]] = [:]
    /// What the answer being worked out for a reader went by; nil for every other answer, which notes nothing.
    var reading: Reading?
    /// What each node and list kept in `sets` and in `sharing` went by, for a reader's answers: what a node that is used again
    /// adds to what the answer went by.
    var settings: [PlanNodeID: Reading] = [:]
    var sharedSettings: [SharedPlan: [PlanNodeID: Reading]] = [:]
    var sharingSettings: [PlanNodeID: Reading]?
    /// Every name in the query's range, once read all at once, by place in file order.
    private var everyName: [String?]?
    private var named: TitleIndex?
    /// Each shape's properties as JSON, once.
    private var encoded: [ShapeID: JSONObject] = [:]
    /// Why live values of the shapes read aren't known, or not all of each, by name; and why none of a shape's is.
    private var unsaid: [ShapeID: (byName: [String: String], whole: String?)] = [:]
    /// The shapes whose live values a test or a row went by and nobody has said, with why.
    var passedOver: MissingValues = [:]
    /// What each shape read shows beyond what it holds (`QueryShownValues`), once.
    private var shownValues: [ShapeID: JSONObject] = [:]
    /// The shapes whose attributes or text the query read.
    private var read: Set<ShapeID> = []
    /// The shapes each board is inside (its owner, the containers that one is in, and so on up), the
    /// nearest first.
    private var ancestry: [BoardID: [ShapeID]] = [:]
    /// The shapes a shape each container holds is inside, the nearest first: the container, the
    /// containers it's in, its board's owner, and so on up.
    private var holding: [ShapeID: [ShapeID]] = [:]
    private var emptyNameTests: [EmptyNameTest] = []
    private var ticks = 0
    private var stretchStart: UInt64

    init(snapshot: QuerySnapshot, vocabulary: QueryVocabulary, facts: MainFacts) {
        self.snapshot = snapshot
        self.vocabulary = vocabulary
        self.facts = facts
        kinds = Dictionary(vocabulary.kinds.map { ($0.kind, KindFacts($0, live: snapshot.live[$0.kind])) }, uniquingKeysWith: { first, _ in first })
        stretchStart = threadCPU()
    }

    /// Runs `work` over a snapshot handed over whole, off the main actor: the snapshot is taken out
    /// of `handover`, so the evaluation is its last holder, and it's freed, with all the evaluation
    /// read, before this returns.
    @concurrent
    nonisolated static func perform<Answer: Sendable>(_ handover: Handover<QuerySnapshot>, vocabulary: QueryVocabulary, facts: MainFacts,
                                                      _ work: @Sendable (Evaluation) throws(EvaluationStop) -> Answer) async -> Performed<Answer> {
        guard let snapshot = handover.take() else { return Performed(outcome: .failure(.cancelledQuery), stats: Stats()) }
        let evaluation = Evaluation(snapshot: snapshot, vocabulary: vocabulary, facts: facts)
        let outcome: Result<Answer, QueryError>
        do throws(QueryError) {
            outcome = .success(try await evaluation.drive(work))
        } catch {
            outcome = .failure(error)
        }
        return Performed(outcome: outcome, stats: evaluation.finish())
    }

    /// Runs `work` over a snapshot, in this turn of the main actor, answering at once what it stops
    /// for: no slice waits for the main queue, so what it asks is asked in one go, however much
    /// there is. The evaluation is let go of here.
    @MainActor
    static func performNow<Answer: Sendable>(_ snapshot: QuerySnapshot, vocabulary: QueryVocabulary, facts: MainFacts,
                                             _ work: (Evaluation) throws(EvaluationStop) -> Answer) -> Performed<Answer> {
        let evaluation = Evaluation(snapshot: snapshot, vocabulary: vocabulary, facts: facts)
        let outcome: Result<Answer, QueryError>
        do throws(QueryError) {
            outcome = .success(try evaluation.driveNow(work))
        } catch {
            outcome = .failure(error)
        }
        return Performed(outcome: outcome, stats: evaluation.finish())
    }

    /// Runs `work` until it answers or is refused, and each time it stops for the main actor asks
    /// it, in slices (each a main-actor job of its own, the evaluation waiting for it, so everything
    /// else the main actor does runs between them), and runs it again from the start. `work` is
    /// the evaluation's own functions, which keep what they worked out, so a run again goes on
    /// where the last one stopped, not over.
    func drive<Answer>(_ work: (Evaluation) throws(EvaluationStop) -> Answer) async throws(QueryError) -> Answer {
        while true {
            do throws(EvaluationStop) {
                return try work(self)
            } catch {
                if case .refused(let refusal) = error { throw refusal }
            }
            try await answerAsked()
        }
    }

    /// Asks the main actor what the evaluation stopped for, in slices (each a main-actor job of its own, the evaluation waiting
    /// for it), and keeps the answers.
    func answerAsked() async throws(QueryError) {
        if !unprepared.isEmpty {
            try cancelledCheck()
            pause()
            let prepared: PreparedWords
            do throws(QueryError) {
                prepared = try await facts.prepare(unprepared)
            } catch {
                resume()
                throw error
            }
            resume()
            install(prepared)
        }
        let asks = asking
        asking = []
        for var ask in asks {
            while !ask.rest.isEmpty {
                try cancelledCheck()
                pause()
                let answered: MainSlice
                do throws(QueryError) {
                    answered = try await facts.answer(ask)
                } catch {
                    resume()
                    throw error
                }
                resume()
                ask = learned(answered, of: ask)
            }
        }
        try cancelledCheck()
    }

    /// `drive` in this turn of the main actor: what `work` stops for is asked at once, a slice after
    /// a slice with nothing between them.
    @MainActor
    func driveNow<Answer>(_ work: (Evaluation) throws(EvaluationStop) -> Answer) throws(QueryError) -> Answer {
        while true {
            do throws(EvaluationStop) {
                return try work(self)
            } catch {
                if case .refused(let refusal) = error { throw refusal }
            }
            try answerAskedNow()
        }
    }

    /// `answerAsked` in this turn of the main actor: a slice after a slice with nothing between them.
    @MainActor
    func answerAskedNow() throws(QueryError) {
        if !unprepared.isEmpty {
            try cancelledCheck()
            install(try facts.prepare(unprepared))
        }
        let asks = asking
        asking = []
        for var ask in asks {
            while !ask.rest.isEmpty {
                try cancelledCheck()
                ask = learned(try facts.answer(ask), of: ask)
            }
        }
        try cancelledCheck()
    }

    /// Keeps what the main actor answered of the first shapes of `ask`, and what of it is left.
    private func learned(_ answered: MainSlice, of ask: MainAsk) -> MainAsk {
        switch (answered, ask.kind) {
        case (.names(let answers, _), .names):
            for (id, title) in answers { names.updateValue(title, forKey: id) }
            stats.derivedNames += answers.count
        case (.verdicts(let answers, _), .verdicts(let word)):
            told[word, default: [:]].merge(answers) { _, new in new }
        case (.problems(let answers, _), .problems(let words)):
            problemsTold[words, default: [:]].merge(answers) { _, new in new }
        default:
            break
        }
        var rest = ask
        rest.rest = ask.rest.dropFirst(answered.done)
        return rest
    }

    /// The stop for the main actor: the shapes `ask` names are asked, and the evaluation is run again.
    private func stop(asking ask: MainAsk) -> EvaluationStop {
        asking.append(ask)
        return .needsMain
    }

    /// Takes the prepared values of words the main actor prepared for it.
    private func install(_ prepared: PreparedWords) {
        snapshot = snapshot.adding(words: prepared.values)
        wordFacts.merge(prepared.facts) { _, new in new }
        unprepared = []
    }

    /// What it cost, its last stretch counted.
    private func finish() -> Stats {
        pause()
        return stats
    }

    // MARK: Time and cancellation

    /// Every so many shapes, whether the query's been cancelled.
    private func tick() throws(EvaluationStop) {
        ticks &+= 1
        if ticks % QueryBudget.cancellationStride == 0 { try checkCancelled() }
    }

    func checkCancelled() throws(EvaluationStop) {
        if Task.isCancelled { throw .cancelled }
    }

    private func cancelledCheck() throws(QueryError) {
        if Task.isCancelled { throw .cancelledQuery }
    }

    /// Ends a stretch off the main actor, before a slice.
    func pause() {
        stats.offMain += threadCPU() - stretchStart
    }

    /// Starts one, after a slice (on whatever thread the evaluation goes on on).
    func resume() {
        stretchStart = threadCPU()
    }

    // MARK: Answers

    /// The plan's answer: its titles and ids checked, what it matches in file order, the first
    /// `limit` as rows (none when only counting), and the warnings. Put together where `grouping` says how: `limit` groups, and no rows.
    func answer(_ plan: QueryPlan, limit: Int, countOnly: Bool, properties: QueryRequest.Properties, grouping: GroupPlan? = nil) throws(EvaluationStop) -> QueryResult {
        try checkNames(in: plan)
        let found = try matches(plan.root, among: .all)
        let countOnly = countOnly || grouping != nil
        // Only rows and groups need the file's order: a count is the set's.
        let matched = countOnly && grouping == nil ? [] : try inFileOrder(found)
        let groups: QueryGroups? = if let grouping { try self.groups(of: matched, by: grouping, limit: limit) } else { nil }
        var rows = countOnly ? [] : try self.rows(matched.prefix(limit), properties: properties)
        try listProblems(on: &rows, words: plan.uses.pseudoClasses)
        addMembers(to: &rows, words: plan.uses.pseudoClasses)
        try addShown(to: &rows)
        let absent = absent(words: plan.uses.pseudoClasses)
        var warnings: [QueryWarning] = []
        if !countOnly, found.count > rows.count {
            let more = limit > Int.max / 10 ? Int.max : limit * 10
            warnings.append(QueryWarning(.limited, "\(rows.count) of \(found.count) listed. --limit \(more) lists more; --count only counts."))
        }
        if let groups, groups.count > groups.groups.count {
            let more = limit > Int.max / 10 ? Int.max : limit * 10
            warnings.append(QueryWarning(.limited, "\(groups.groups.count) of \(groups.count) groups listed. --limit \(more) lists more."))
        }
        if let editing = snapshot.editing, read.contains(editing) || rows.contains(where: { $0.id == editing }) {
            try readNames([editing])
            let who = name(editing).map { "“\($0)”" } ?? entry(editing).map { indefinite($0.kind.label).capitalizedFirst } ?? "A shape"
            warnings.append(QueryWarning(.editing, "\(who) is being typed into; its text may still change."))
        }
        warnings += try titleWarnings()
        warnings += try unansweredWarnings()
        return QueryResult(query: plan.canonical, count: found.count, rows: rows, warnings: warnings, shown: snapshot.shown,
                           shownPath: snapshot.shownPath, absent: absent, groups: groups)
    }

    /// The shapes whose live values the query went by and nobody has said, by their names, in file order.
    func unansweredWarnings() throws(EvaluationStop) -> [QueryWarning] {
        guard !passedOver.isEmpty else { return [] }
        let ids = try inFileOrder(Set(passedOver.keys))
        try readNames(ids)
        return [.unanswered(ids.map { id in (name(id) ?? entry(id).map { "an untitled \($0.kind.label.lowercased())" } ?? "a shape", passedOver[id] ?? "") })]
    }

    /// What each request of a batch matches (`QueryState.matches(_:)`), in order, all over this one
    /// snapshot: its names checked, what it matches among every shape, those `admitting` takes (asked
    /// here, off the main actor, of each, before `limit`), the first `limit` in file order and how
    /// many in all, and how many of those it turned away `holdingBack` takes. What the requests read
    /// is shared: the shapes walked, the names read (named and derived, once for all) and the title
    /// index; what each node matched is not, as a plan's nodes are its own, and each request has its
    /// own `scope`. A request refused (`unknown_title`, or `unknown_id` for a scope no shape has) is
    /// one answer, not the batch's; a cancellation is the batch's. A request that stops for the main
    /// actor is worked out again from where it began: the answers of those before it are kept, and
    /// what its own nodes matched.
    func admitted(_ batch: [BatchedQuery]) throws(EvaluationStop) -> [Result<QueryMatches, QueryError>] {
        while admittedAnswers.count < batch.count {
            let query = batch[admittedAnswers.count]
            try checkCancelled()
            snapshot = snapshot.reading(query.request.edges)
            scope = query.request.scope
            let plan = SharedPlan(text: query.plan.text, view: query.request.edges)
            sharing = shared.removeValue(forKey: plan) ?? [:]
            defer {
                shared[plan] = sharing
                sharing = nil
            }
            if !answering {
                sets.removeAll(keepingCapacity: true)
                arrivals = query.request.findsParts ? [:] : nil
                emptyNameTests.removeAll()
                read.removeAll()
                answering = true
            }
            do throws(EvaluationStop) {
                // A text's names are the file's, whatever the request is bound to: found right once. What it is bound to is
                // each request's own.
                if !namesChecked.contains(query.plan.text) {
                    try checkNames(in: query.plan)
                    namesChecked.insert(query.plan.text)
                } else {
                    try checkScope(of: query.plan)
                }
                let found = try matches(query.plan.root, among: .all)
                var kept: Set<ShapeID> = []
                kept.reserveCapacity(found.count)
                var heldBack = 0
                let holdingBack = query.request.holdingBack
                for id in found {
                    try tick()
                    guard let entry = entry(id) else { continue }
                    if query.request.admitting(entry.record) {
                        kept.insert(id)
                    } else if let holdingBack, holdingBack(entry.record) {
                        heldBack += 1
                    }
                }
                let ids = Array(try inFileOrder(kept).prefix(max(query.request.limit, 1)))
                let parts = arrivals.map { rows(among: $0, of: Set(ids)) } ?? []
                admittedAnswers.append(.success(QueryMatches(canonical: query.plan.canonical, ids: ids, count: kept.count, heldBack: heldBack,
                                                             parts: parts, revision: snapshot.revision)))
                answering = false
            } catch {
                guard case .refused(let refusal) = error else { throw error }
                switch refusal.reason {
                case .cancelled, .tooSlow, .boardClosed: throw error
                default:
                    admittedAnswers.append(.failure(refusal))
                    answering = false
                }
            }
        }
        return admittedAnswers
    }

    /// A standing query's ask (`StandingQuery`): every match and what each anchor matched, for the
    /// whole file; or, for a commit's shapes, which of them match, once the shapes `checked` are found
    /// to leave every anchor as the last whole answer had it (inside ones first, so each is checked
    /// with those inside it as kept). An anchor they move makes it the whole file's ask, over this
    /// snapshot (`escalated`). Names are not checked: a title or id no shape has matches nothing, so
    /// "no bugs" holds of every shape while no type is called Bug.
    func standing(_ ask: StandingAsk) throws(EvaluationStop) -> StandingAnswer {
        if let escalated = askedWhole { return try wholeFile(ask, escalated: escalated) }
        guard let shapes = ask.shapes else { return try wholeFile(ask, escalated: false) }
        sets.merge(ask.anchors) { kept, _ in kept }
        for anchor in ask.anchorPlaces {
            try checkCancelled()
            guard let kept = ask.anchors[anchor.id], try matches(anchor, among: .only(ask.checked)) == kept.intersection(ask.checked)
            else { return try wholeFile(ask, escalated: true) }
        }
        try checkCancelled()
        return .shapes(matching: try matches(ask.plan.root, among: .only(shapes)))
    }

    /// The whole file's answer to a standing query: every match, and every anchor's among every shape
    /// (one the plan's answer never reached, as a compound that matched nothing before it, is worked out too).
    private func wholeFile(_ ask: StandingAsk, escalated: Bool) throws(EvaluationStop) -> StandingAnswer {
        if askedWhole == nil {
            sets.removeAll(keepingCapacity: true)
            askedWhole = escalated
        }
        let found = try matches(ask.plan.root, among: .all)
        var anchors: [PlanNodeID: Set<ShapeID>] = [:]
        for anchor in ask.anchorPlaces {
            try checkCancelled()
            anchors[anchor.id] = try matches(anchor, among: .all)
        }
        return .whole(matches: found, anchors: anchors, escalated: escalated)
    }

    /// What each request of a batch reaches (`QueryState.reaches(_:)`), in order, all over this one
    /// snapshot, as `admitted` answers a batch: each request is its own (its `scope`, what its nodes
    /// matched), what the requests read is shared, a request refused (an unknown id, a query that is
    /// not one) is one answer, and a cancellation or the deadline is the batch's.
    func reaches(_ batch: [BatchedReach]) throws(EvaluationStop) -> [Result<QueryReach, QueryError>] {
        while reachAnswers.count < batch.count {
            let query = batch[reachAnswers.count]
            try checkCancelled()
            snapshot = snapshot.reading(query.request.edges)
            do throws(EvaluationStop) {
                reachAnswers.append(.success(try reach(query)))
            } catch {
                guard case .refused(let refusal) = error else { throw error }
                switch refusal.reason {
                case .cancelled, .tooSlow, .boardClosed: throw error
                default:
                    reachAnswers.append(.failure(refusal))
                    reaching = nil
                }
            }
        }
        scope = nil
        return reachAnswers
    }

    /// A reach part way: its walk, the connections found so far, and where in the layer being
    /// stepped from the place to step from next is. Kept when the reach stops for the main actor,
    /// so it goes on from the step that stopped.
    private final class ReachProgress {
        var walk: LayeredWalk
        var runs: [Run] = []
        var position = 0

        init(starts: [PartAddress]) {
            walk = LayeredWalk(starts: starts)
        }
    }

    /// A connection a reach found from a place it stepped from: the carrier, where in the walk that
    /// place is and the layer it was stepped from in, the place the connection runs to, and the
    /// stand-in that end was as drawn, if it was one.
    private struct Run {
        let carrier: ShapeID
        let from: Int
        let layer: Int
        let to: PartAddress
        let standIn: ShapeID?
    }

    /// The layered walk of one request (`LayeredWalk`), from its start, or its several: each place first met in the
    /// last layer is stepped from, the step's query evaluated bound to it (`scope`), and every shape
    /// it matches is come to where the edges at the scope come in (`arrivals`), at a row of it or as
    /// a whole, and as a whole where none does (a step that follows no edge). A place met is new (its
    /// hop this layer's), met again in this layer (one more way in) or met before, in an earlier
    /// layer, this one or as the start, and left alone: so a cycle ends where it began and the start's
    /// shape is never in the answer. The connections the `between` query finds from a place stepped
    /// from are kept with the end they run to and sorted after the walk: from a layer to the next is
    /// travelled (lit at its far end's hop and share), any other between two places of the reach is
    /// spared. A travelled connection whose far end, as its carrier emitted it, was a stand-in for the
    /// shape it leads to (an arrow bound to a pill; the resolved view forwards it, and an edge
    /// remembers where) adds that stand-in to the answer, at the hop and share of what it stands for:
    /// the pill the reach goes into lights, one that only stands for a shape reached elsewhere does
    /// not.
    ///
    /// A step that is one transitive relation of `:scope` (`:is-a(:scope)`) is evaluated once, from
    /// the start: its matches are all at hop 1, and expanding them finds nothing new.
    private func reach(_ query: BatchedReach) throws(EvaluationStop) -> QueryReach {
        let starts = query.request.starts
        for start in starts where entry(start.shape) == nil { throw .refused(unknownID(start.shape, span: nil)) }
        let progress: ReachProgress
        if let begun = reaching {
            progress = begun
        } else {
            scope = starts.first
            emptyNameTests.removeAll()
            sets.removeAll(keepingCapacity: true)
            try checkNames(in: query.step)
            if let between = query.between { try checkNames(in: between) }
            progress = ReachProgress(starts: starts)
            reaching = progress
        }
        let once = isTransitiveRelation(query.step)
        // A walk that starts at a stand-in (a pill hovered) takes its first step in the literal view too, where the stand-in's own
        // arrows are its own, so their far ends are hop 1 as a one-hop ask of both views finds them, and goes on in the resolved view.
        let base = snapshot, literal = snapshot.reading(.literal)
        let startsAtStandIn = base.topology.view == .resolved
            && starts.contains { entry($0.shape).map { base.topology.standInKinds.contains($0.record.kind) } == true }
        repeat {
            let frontier = progress.walk.frontier, layer = progress.walk.layer
            while progress.position < frontier.count {
                let at = frontier[progress.position], place = progress.walk.met[at].place
                try checkCancelled()
                scope = place
                readRows = progress.walk.followsReadRows(of: place)
                var found: LayeredWalk.Steps = [:], runs: [Run] = []
                let views = startsAtStandIn && layer == 1 ? [literal, base] : [base]
                for view in views {
                    snapshot = view
                    sets.removeAll(keepingCapacity: true)
                    arrivals = [:]
                    let matched = try matches(query.step.root, among: .all)
                    found.merge(places(of: matched)) { $0 || $1 }
                    guard let between = query.between else { continue }
                    // What each node matched is its plan's: the between query's nodes are numbered as the step's are.
                    sets.removeAll(keepingCapacity: true)
                    for carrier in try matches(between.root, among: .all) {
                        try tick()
                        for edge in snapshot.topology.edges(carriedBy: carrier) where edge.isConnection {
                            func run(from part: PartID?, to: PartAddress, drawnTo literal: ShapeID) {
                                // Between two rows of the shape, it runs the way the step goes.
                                guard follows(part, from: place, readRows: readRows), to != place, edge.source != edge.target || found[to] != nil
                                else { return }
                                runs.append(Run(carrier: carrier, from: at, layer: layer, to: to, standIn: literal == to.shape ? nil : literal))
                            }
                            if edge.source == place.shape {
                                run(from: edge.sourcePart, to: self.place(edge.target, at: edge.targetPart), drawnTo: edge.literalTarget)
                            }
                            if edge.target == place.shape {
                                run(from: edge.targetPart, to: self.place(edge.source, at: edge.sourcePart), drawnTo: edge.literalSource)
                            }
                        }
                    }
                }
                snapshot = base
                #if DEBUG
                stats.reachSteps += views.count
                #endif
                progress.runs += runs
                progress.walk.meet(found, from: at)
                progress.position += 1
            }
            progress.position = 0
        } while !once && progress.walk.advance()
        scope = nil
        readRows = true
        arrivals = nil
        reaching = nil
        return sorted(progress.walk, progress.runs, from: Set(starts.map(\.shape)), strength: query.request.strength)
    }

    /// Where a step comes to the shapes it matched: at the places the edges at the scope lead to (`arrivals`), and as a whole
    /// where none leads to the shape.
    private func places(of matched: Set<ShapeID>) -> LayeredWalk.Steps {
        var places: LayeredWalk.Steps = [:], led: Set<ShapeID> = []
        for (place, alongReadRow) in arrivals ?? [:] where matched.contains(place.shape) {
            places[place] = alongReadRow
            led.insert(place.shape)
        }
        for shape in matched where !led.contains(shape) { places[PartAddress(shape)] = false }
        return places
    }

    /// The rows among the places some steps lead to, of these shapes.
    private func rows(among places: LayeredWalk.Steps, of shapes: Set<ShapeID>) -> [PartAddress] {
        places.keys.filter { $0.part != nil && shapes.contains($0.shape) }
    }

    /// What the walk met and the connections it found, as a reach: the shapes by the nearest of their
    /// places, the rows come in at, the connections travelled and spared, and the stand-ins gone into
    /// added, nearest hop first.
    private func sorted(_ walk: LayeredWalk, _ runs: [Run], from starts: Set<ShapeID>, strength: (@Sendable (Int, Double) -> Double)?) -> QueryReach {
        var lit: [ShapeID: QueryReach.End] = [:], carriers: [ShapeID] = []
        var spared: [QueryReach.Spared] = [], sparing: [ShapeID: Int] = [:]
        /// Whether a is stronger by the request's measure, else nearer, or as near and greater in share.
        func stronger(_ a: QueryReach.End, than b: QueryReach.End) -> Bool {
            if let strength {
                let x = strength(a.hop, a.share), y = strength(b.hop, b.share)
                if x != y, !x.isNaN, !y.isNaN { return x > y }
            }
            return a.hop != b.hop ? a.hop < b.hop : a.share > b.share
        }
        /// The weaker of the two ends of a run.
        func weaker(_ a: QueryReach.End, _ b: QueryReach.End) -> QueryReach.End { stronger(a, than: b) ? b : a }

        // The shapes, each at the hop of the nearest of its places, with what reaches it there at any of them.
        var found: [(id: ShapeID, at: QueryReach.End, ways: Int)] = [], position: [ShapeID: Int] = [:]
        var parts: [(id: PartAddress, at: QueryReach.End)] = []
        for met in walk.met where met.hop > 0 {
            let at = QueryReach.End(hop: met.hop, share: met.share), shape = met.place.shape
            if met.place.part != nil { parts.append((met.place, at)) }
            if starts.contains(shape) { continue }
            if let known = position[shape] {
                if found[known].at.hop == at.hop, at.hop > 1 { found[known].at.share += at.share }
            } else {
                position[shape] = found.count
                found.append((shape, at, 0))
            }
        }
        var counted: Set<Way> = []
        for step in walk.steps {
            let from = walk.met[step.from].place.shape, to = walk.met[step.to]
            if let known = position[to.place.shape], found[known].at.hop == to.hop, counted.insert(Way(from: from, to: to.place.shape)).inserted {
                found[known].ways += 1
            }
        }
        func ways(into shape: ShapeID) -> Int { position[shape].map { found[$0].ways } ?? 1 }

        var standIns: [ShapeID: Int] = [:], standInParts: Set<PartAddress> = []
        for run in runs {
            guard let met = walk[run.to] else { continue }
            let near = QueryReach.End(hop: walk.met[run.from].hop, share: walk.met[run.from].share), far = QueryReach.End(hop: met.hop, share: met.share)
            if met.hop == run.layer {
                if let known = lit[run.carrier] {
                    if stronger(far, than: known) { lit[run.carrier] = far }
                } else {
                    lit[run.carrier] = far
                    carriers.append(run.carrier)
                }
                guard let standIn = run.standIn, !starts.contains(standIn), entry(standIn) != nil else { continue }
                if let known = standIns[standIn] {
                    if stronger(far, than: found[known].at) { (found[known].at, found[known].ways) = (far, ways(into: run.to.shape)) }
                } else if position[standIn] == nil {
                    standIns[standIn] = found.count
                    found.append((standIn, far, ways(into: run.to.shape)))
                }
                // One drawn with its shape's rows shows the row come in at.
                if let part = met.place.part, standInParts.insert(PartAddress(standIn, part: part)).inserted {
                    parts.append((PartAddress(standIn, part: part), far))
                }
            } else if let known = sparing[run.carrier] {
                let old = weaker(spared[known].from, spared[known].to), new = weaker(near, far)
                if stronger(new, than: old) { spared[known] = QueryReach.Spared(carrier: run.carrier, from: near, to: far) }
            } else {
                sparing[run.carrier] = spared.count
                spared.append(QueryReach.Spared(carrier: run.carrier, from: near, to: far))
            }
        }
        spared.removeAll { lit[$0.carrier] != nil }
        // Nearest hop first: what the walk met is, so the stand-ins go in among it.
        if !standIns.isEmpty { found = found.enumerated().sorted { ($0.element.at.hop, $0.offset) < ($1.element.at.hop, $1.offset) }.map(\.element) }
        if !standInParts.isEmpty { parts = parts.enumerated().sorted { ($0.element.at.hop, $0.offset) < ($1.element.at.hop, $1.offset) }.map(\.element) }
        return QueryReach(ids: found.map(\.id), hops: found.map(\.at.hop), ways: found.map(\.ways), shares: found.map(\.at.share),
                          parts: parts.map(\.id), partHops: parts.map(\.at.hop), partShares: parts.map(\.at.share),
                          carriers: carriers, carrierHops: carriers.map { lit[$0]?.hop ?? 0 }, carrierShares: carriers.map { lit[$0]?.share ?? 1 },
                          spared: spared, revision: snapshot.revision)
    }

    /// A shape a step leads to another from: one of its ways in.
    private struct Way: Hashable {
        let from: ShapeID
        let to: ShapeID
    }

    /// Whether a step is one transitive relation of `:scope` alone (`:is-a(:scope)`): what it finds
    /// from the start is all it finds, so a reach evaluates it once.
    private func isTransitiveRelation(_ plan: QueryPlan) -> Bool {
        guard plan.root.items.count == 1, case .fileRelation(let word, let anchor) = plan.root.items[0].unwrapped.op, anchor.isScope,
              case .fileRelation(let relation)? = vocabulary.contributedWords[word]?.meaning else { return false }
        return relation.transitive
    }

    /// Named shapes for `--ask`'s titles, up to `limit`, each name, kind and place once: first those
    /// whose names share a word of 3 letters or more with the question (any case), then those on the
    /// board shown, then the rest, each in file order.
    func titles(for question: String, limit: Int) throws(EvaluationStop) -> [QueryTitle] {
        let limit = max(limit, 0)
        let index = try titleIndex()
        let universe = try universe()
        guard limit > 0, let every = everyName else { return [] }
        let asked = Self.words(question)
        var tiers: [[QueryTitle]] = [[], [], []]
        var seen: Set<TitlePlace> = []
        for (place, title) in every.enumerated() {
            guard let title else { continue }
            try tick()
            let id = universe.order[place], entry = universe.entries[place]
            // Only a name some other shape has too can be listed twice.
            var inside: [String]?
            if index.isShared(title) {
                let names = ancestors(id).reversed().map(containerName)
                guard seen.insert(TitlePlace(title: title, kind: entry.record.kind, inside: names)).inserted else { continue }
                inside = names
            }
            let tier = Self.sharesWord(title, with: asked) ? 0 : entry.board == snapshot.shown ? 1 : 2
            // No more of a tier than are listed; and once the first has as many, nothing after it is.
            guard tiers[tier].count < limit else { continue }
            tiers[tier].append(QueryTitle(title: title, id: id, kind: entry.record.kind, board: entry.board,
                                          inside: inside ?? ancestors(id).reversed().map(containerName)))
            if tiers[0].count == limit { break }
        }
        return Array(tiers.joined().prefix(limit))
    }

    /// A name, its kind and the names of the boards it's inside: what `--ask`'s titles list once.
    private struct TitlePlace: Hashable {
        let title: String
        let kind: ShapeKind
        let inside: [String]
    }

    /// Words of 3 letters or more, lowercased.
    private static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.filter { $0.count >= 3 }.map(String.init))
    }

    /// Whether `text` has one of `words` (`words(_:)`'s) among its own, without collecting them: an
    /// ASCII text a byte at a time (its letters and digits are the words' characters), any other as
    /// `words(_:)` reads it.
    private static func sharesWord(_ text: String, with words: Set<String>) -> Bool {
        guard !words.isEmpty else { return false }
        var ascii = true
        let found = text.utf8.withContiguousStorageIfAvailable { bytes -> Bool in
            var start = 0
            for end in 0...bytes.count {
                let byte = end < bytes.count ? bytes[end] : 0x20
                if byte >= 0x80 {
                    ascii = false
                    return false
                }
                let isWordByte = (byte >= 0x30 && byte <= 0x39) || ((byte | 0x20) >= 0x61 && (byte | 0x20) <= 0x7A)
                if isWordByte { continue }
                if end - start >= 3,
                   words.contains(String(decoding: bytes[start..<end].lazy.map { $0 >= 0x41 && $0 <= 0x5A ? $0 | 0x20 : $0 }, as: UTF8.self)) {
                    return true
                }
                start = end + 1
            }
            return false
        }
        guard let found, ascii else { return !words.isDisjoint(with: Self.words(text)) }
        return found
    }

    /// The board shown and the names of the boards on the way to it, and the shapes the selection
    /// word (`querySelection`) took, up to `limit`, with how many it took in all.
    func whereThePersonIs(selectionWord: String?, limit: Int) throws(EvaluationStop) -> QueryWhere {
        let owners = snapshot.shownPath.compactMap(\.owner)
        var selected: [ShapeID] = []
        if let selectionWord, let taken = snapshot.words[selectionWord] as? SelectedShapes {
            for id in taken.ids where entry(id) != nil { selected.append(id) }
        }
        let listed = Array(selected.prefix(max(limit, 0)))
        try readNames(owners + listed)
        let shapes = listed.compactMap { id in entry(id).map { QuerySelected(id: id, kind: $0.record.kind, title: name(id)) } }
        return QueryWhere(board: snapshot.shown, path: owners.map(containerName), selected: shapes, selectedCount: selected.count)
    }

    // MARK: Names and ids

    /// Refuses, before anything is answered, every id no shape the query ranges over has (and the
    /// shape the request is bound to, where the query says `:scope`), every name none has, and every
    /// name standing where a container goes whose shapes are all of kinds that hold no shapes: the
    /// problems in the order they're in the query. A name no shape has that stands for an edge
    /// word's or a relation's anchor may be one a shape that's gone had: when an edge it follows
    /// points at a shape that isn't there, the hint says how to find what carries it.
    func checkNames(in plan: QueryPlan) throws(EvaluationStop) {
        var titles: [PlanNode] = [], ids: [PlanNode] = []
        var anchoring: [PlanNodeID: [(types: PlanEdgeTypes, end: AnchorEnd)]] = [:]
        plan.root.forEachNode { node in
            switch node.op {
            case .title: titles.append(node)
            case .id: ids.append(node)
            case .edges(let word, let anchor, let second, let types, _):
                if let end = AnchorEnd(word) {
                    for title in anchor.subjectTitles { anchoring[title, default: []].append((types, end)) }
                }
                for title in second?.subjectTitles ?? [] { anchoring[title, default: []].append((types, .either)) }
            case .relation(_, let anchor, let types, let direction):
                for title in anchor.subjectTitles { anchoring[title, default: []].append((types, AnchorEnd(direction))) }
            default: break
            }
        }
        var problems: [QueryError] = []
        for node in ids {
            guard case .id(let id) = node.op, entry(id) == nil else { continue }
            problems.append(unknownID(id, span: node.span))
        }
        problems += unknownScope(of: plan)
        if !titles.isEmpty {
            let index = try titleIndex()
            for node in titles {
                guard case .title(let folded, let written) = node.op else { continue }
                guard let named = index.shapes(named: folded) else {
                    let guesses = Suggestions.closest(to: written, among: index.names, limit: 3).map(quoted)
                    let gone = try anchoring[node.id].flatMap(danglingHint)
                    problems.append(QueryError(unknownTitle: written, hint: sentences(didYouMean(guesses), gone), span: node.span))
                    continue
                }
                if plan.containerTitles.contains(node.id), let refusal = holdsNothing(written, named, span: node.span) { problems.append(refusal) }
            }
        }
        guard !problems.isEmpty else { return }
        var unique: [QueryError] = []
        for problem in problems where !unique.contains(problem) { unique.append(problem) }
        let ordered = unique.enumerated().sorted { a, b in
            (a.element.span?.offset ?? Int.max, a.offset) < (b.element.span?.offset ?? Int.max, b.offset)
        }.map(\.element)
        throw .refused(QueryError(collecting: ordered))
    }

    /// Refuses the shape a request is bound to, if it is none the query ranges over: what is each request's own, where the
    /// names in its text are the file's.
    func checkScope(of plan: QueryPlan) throws(EvaluationStop) {
        let problems = unknownScope(of: plan)
        if !problems.isEmpty { throw .refused(QueryError(collecting: problems)) }
    }

    /// The shape a request is bound to is named where its query says `:scope`, as an id is: a problem for each place, while it
    /// is no shape the query ranges over.
    private func unknownScope(of plan: QueryPlan) -> [QueryError] {
        guard let scope, entry(scope.shape) == nil else { return [] }
        return plan.uses.scope.map { unknownID(scope.shape, span: $0.span) }
    }

    /// Why an id names no shape the query ranges over: gone from the file, on a board the app can't
    /// show, or kept aside.
    func unknownID(_ id: ShapeID, span: QuerySpan?) -> QueryError {
        switch snapshot.topology.end(id) {
        case .missing:
            QueryError(.unknownID, "No shape the app can show has that id: it may have been deleted.",
                       hint: "Run the query that gave it again.", span: span)
        case .unavailable:
            QueryError(.unknownID, "That shape is on a board the app can't show.", span: span)
        case .live:
            QueryError(.unknownID, "That shape is kept aside: the app can't read it.", span: span)
        }
    }

    /// Which end of an edge an anchor is, as the word that has it reads edges: the target of
    /// `:edge-to`'s, the source of `:edge-from`'s, either of `:connected-to`'s; none, for the
    /// anchor of `:start-of` and `:end-of`, which is the connection that carries the edge.
    enum AnchorEnd {
        case source, target, either

        init?(_ word: Word) {
            switch word {
            case .edgeTo, .upstreamOf, .endsAt: self = .target
            case .edgeFrom, .downstreamOf, .startsAt: self = .source
            case .startOf, .endOf: return nil
            default: self = .either
            }
        }

        init(_ direction: EdgeDirection) {
            switch direction {
            case .outgoing: self = .target
            case .incoming: self = .source
            case .either: self = .either
            }
        }
    }

    /// For a name no shape has, standing for anchors: when an edge of the types one follows has, at
    /// the anchor's end, a shape the query can't see (gone, kept aside, or on a board the app can't
    /// show) and a carrier it can, the words that find such carriers (`:dangling`), the first such
    /// anchor's; nil for none.
    private func danglingHint(_ anchors: [(types: PlanEdgeTypes, end: AnchorEnd)]) throws(EvaluationStop) -> String? {
        for (types, end) in anchors {
            for edge in snapshot.topology.edges(ofType: types.filter) {
                try tick()
                let source = edge.source != edge.carrier && entry(edge.source) == nil
                let target = edge.target != edge.carrier && entry(edge.target) == nil
                let dangles = switch end {
                case .source: source
                case .target: target
                case .either: source || target
                }
                guard dangles, entry(edge.carrier) != nil else { continue }
                let written = types.types.map(vocabulary.written)
                let word = written.map { ":\(Word.dangling.rawValue)(\($0.map(\.term).joined(separator: "|")))" } ?? ":\(Word.dangling.rawValue)"
                let named = written.map { Queries.listed($0.map(\.type.rawValue)) + " " } ?? ""
                return "Some \(named)edges point at shapes that aren't there: \(word) finds what carries them."
            }
        }
        return nil
    }

    /// The kinds of the shapes each name (folded) names, for a refusal's hints that wait on what a
    /// title names (`HintPremise`): none for a name no shape has.
    func kinds(named names: Set<String>) throws(EvaluationStop) -> [String: Set<ShapeKind>] {
        let index = try titleIndex()
        var kinds: [String: Set<ShapeKind>] = [:]
        for name in names {
            kinds[name] = Set((index.shapes(named: name) ?? []).compactMap { entry($0)?.record.kind })
        }
        return kinds
    }

    /// The same for the shapes the word that names types takes as its argument (the types) alone: what a hint that
    /// calls a title a type waits on. The shapes titled so, when the word does not say which it takes.
    func kinds(namedAsTypes names: Set<String>) throws(EvaluationStop) -> [String: Set<ShapeKind>] {
        guard let word = vocabulary.typeWord, case .fileRelation(let relation)? = vocabulary.contributedWords[word]?.meaning,
              let argument = relation.argumentShapes, let prepared = snapshot.words[word] else { return try kinds(named: names) }
        let types = argument(prepared)
        let index = try titleIndex()
        var kinds: [String: Set<ShapeKind>] = [:]
        for name in names {
            kinds[name] = Set((index.shapes(named: name) ?? []).filter(types.contains).compactMap { entry($0)?.record.kind })
        }
        return kinds
    }

    /// A name standing where a container goes, refused when none of its shapes is of a kind that
    /// holds shapes (a board of them, or shapes on its own).
    private func holdsNothing(_ written: String, _ ids: [ShapeID], span: QuerySpan?) -> QueryError? {
        var found: [ShapeKind] = []
        for id in ids {
            guard let kind = entry(id)?.record.kind else { continue }
            if snapshot.topology.containerKinds.contains(kind) { return nil }
            if !found.contains(kind) { found.append(kind) }
        }
        let message = found.count == 1
            ? "\(written) is \(indefinite(found[0].rawValue)), which holds no shapes: nothing is inside it. \(notDrawnWithin)"
            : "No shape titled \(written) holds shapes: nothing is inside it. \(notDrawnWithin)"
        return QueryError(.cannotContain, message, hint: vocabulary.containersListed, span: span)
    }

    /// The shapes `plan`, whose names have been checked, is answered for and not refused: each it names by id and, for each
    /// title standing where a container goes, the first shape so called that can hold shapes.
    func witnesses(of plan: QueryPlan) throws(EvaluationStop) -> [ShapeID] {
        var found: [ShapeID] = [], containers: [String] = []
        plan.root.forEachNode { node in
            switch node.op {
            case .id(let id): found.append(id)
            case .title(let folded, _) where plan.containerTitles.contains(node.id): containers.append(folded)
            default: break
            }
        }
        guard !containers.isEmpty else { return found }
        let index = try titleIndex(), kinds = snapshot.topology.containerKinds
        for title in containers {
            if let holder = index.shapes(named: title)?.first(where: { entry($0).map { kinds.contains($0.record.kind) } ?? false }) { found.append(holder) }
        }
        return found
    }

    /// A shape's name, once read (`readNames`, `readEveryName`): nil for none.
    func name(_ id: ShapeID) -> String? {
        if everyName != nil, let place = walked?.position[id] { return everyName?[place] ?? nil }
        return names[id] ?? nil
    }

    /// Reads the names of those of `ids` not read yet: named ones here, derived ones asked of the
    /// main actor, in file order, all at once (the evaluation stops for them). A shape outside the
    /// query's range has none. Nothing once every name has been read.
    func readNames(_ ids: [ShapeID]) throws(EvaluationStop) {
        guard let naming = vocabulary.naming, everyName == nil else { return }
        var derived: [ShapeID] = [], noted: Set<ShapeID> = []
        for id in ids where names[id] == nil {
            try tick()
            guard let entry = entry(id) else {
                names.updateValue(nil, forKey: id)
                continue
            }
            switch entry.kind.names {
            case .named: names.updateValue(naming.named(entry.record), forKey: id)
            case .derived: if noted.insert(id).inserted { derived.append(id) }
            case .none: names.updateValue(nil, forKey: id)
            }
        }
        guard !derived.isEmpty else { return }
        throw stop(asking: MainAsk(.names, of: try inFileOrder(derived)))
    }

    /// Every name in the query's range, by place in file order, read once: named ones here, in one
    /// pass over the shapes, and derived ones asked of the main actor, in file order, all at once
    /// (but those read already).
    private func readEveryName() throws(EvaluationStop) -> [String?] {
        if let everyName { return everyName }
        let universe = try universe()
        var every = [String?](repeating: nil, count: universe.order.count)
        if let naming = vocabulary.naming {
            var derived: [ShapeID] = []
            for (place, entry) in universe.entries.enumerated() {
                try tick()
                switch entry.kind.names {
                case .named:
                    every[place] = naming.named(entry.record)
                case .derived:
                    let id = universe.order[place]
                    if let known = names[id] {
                        every[place] = known
                    } else {
                        derived.append(id)
                    }
                case .none:
                    break
                }
            }
            if !derived.isEmpty { throw stop(asking: MainAsk(.names, of: derived)) }
        }
        everyName = every
        return every
    }

    /// Every name in the query's range, read once.
    func titleIndex() throws(EvaluationStop) -> TitleIndex {
        if let named { return named }
        let every = try readEveryName()
        let order = try universe().order
        var index = TitleIndex()
        for (place, title) in every.enumerated() {
            guard let title else { continue }
            index.add(title, order[place])
        }
        named = index
        return index
    }

    /// `no_title_match`: each name tested for with `=` that matched nothing and is no shape's, with
    /// up to 3 names it may have meant.
    private func titleWarnings() throws(EvaluationStop) -> [QueryWarning] {
        guard !emptyNameTests.isEmpty else { return [] }
        let index = try titleIndex()
        var warnings: [QueryWarning] = []
        for test in emptyNameTests {
            let exists = test.ignoringCase
                ? index.names.contains { TypedTest.same($0, test.name, ignoringCase: true) }
                : index.shapes(named: test.name) != nil
            guard !exists else { continue }
            let guesses = Suggestions.closest(to: test.name, among: index.names, limit: 3).map(quoted)
            warnings.append(QueryWarning(.noTitleMatch, sentences(QueryError.noShapeTitled(test.name), didYouMean(guesses))!))
        }
        return warnings
    }

    // MARK: The shapes a query ranges over

    /// Every shape on a board the app can show, none kept aside, in file order: walked once, when
    /// something needs them all.
    private func universe() throws(EvaluationStop) -> Universe {
        if let walked { return walked }
        stats.universeWalks += 1
        var built = Universe()
        let count = snapshot.file.shapeCount
        built.order.reserveCapacity(count)
        built.entries.reserveCapacity(count)
        built.position.reserveCapacity(count)
        try snapshot.topology.forEachShape(inFileOrder: { (record, board) throws(EvaluationStop) in
            try tick()
            guard !record.isOpaque, let kind = kinds[record.kind] else { return }
            built.position[record.id] = built.order.count
            built.order.append(record.id)
            built.entries.append(Entry(record: record, board: board, kind: kind))
        })
        walked = built
        return built
    }

    /// A shape the query ranges over, and its board; nil for one it doesn't (gone, kept aside, on a
    /// board the app can't show). O(1) once every shape's been walked, else O(its depth), once.
    func entry(_ id: ShapeID) -> Entry? {
        reading?.note(id)
        if walked != nil { return walked?.entry(id) }
        if let known = looked[id] { return known }
        var found: Entry?
        if let record = snapshot.topology.shape(id), !record.isOpaque, let kind = kinds[record.kind],
           let board = snapshot.file.board(containing: id) {
            found = Entry(record: record, board: board, kind: kind)
        }
        looked.updateValue(found, forKey: id)
        return found
    }

    private func members(_ candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        switch candidates {
        case .only(let ids): return ids
        case .all:
            reading?.noteEveryShape()
            if let everyShape { return everyShape }
            let all = Set(try universe().order)
            everyShape = all
            return all
        }
    }

    /// The candidates as a list: every shape in file order, or some in no order.
    private func pool(_ candidates: Candidates) throws(EvaluationStop) -> [ShapeID] {
        switch candidates {
        case .all:
            reading?.noteEveryShape()
            return try universe().order
        case .only(let ids): return Array(ids)
        }
    }

    private func restrict(_ found: Set<ShapeID>, to candidates: Candidates) -> Set<ShapeID> {
        switch candidates {
        case .all: found
        case .only(let ids): found.count <= ids.count ? found.intersection(ids) : ids.intersection(found)
        }
    }

    private func admits(_ id: ShapeID, _ candidates: Candidates) -> Bool {
        switch candidates {
        case .all: true
        case .only(let ids): ids.contains(id)
        }
    }

    /// Shapes in file order: by where the walk met them, else by their places on the boards above.
    func inFileOrder(_ ids: Set<ShapeID>) throws(EvaluationStop) -> [ShapeID] {
        if let walked, ids.count * 8 > walked.order.count { return walked.order.filter(ids.contains) }
        return try inFileOrder(Array(ids))
    }

    private func inFileOrder(_ ids: [ShapeID]) throws(EvaluationStop) -> [ShapeID] {
        guard ids.count > 1 else { return ids }
        if let walked {
            return ids.sorted { walked.position[$0, default: .max] < walked.position[$1, default: .max] }
        }
        var keyed: [(id: ShapeID, key: [Int])] = []
        keyed.reserveCapacity(ids.count)
        for id in ids {
            try tick()
            keyed.append((id, snapshot.topology.fileOrderKey(of: id) ?? [.max]))
        }
        keyed.sort { $0.key.lexicographicallyPrecedes($1.key) }
        return keyed.map(\.id)
    }

    // MARK: Nodes

    /// What a list matches among the candidates: what any of its items does.
    func matches(_ list: PlanList, among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        guard case .all = candidates else {
            var found: Set<ShapeID> = []
            for item in list.items { found.formUnion(try matches(item, among: candidates)) }
            return found
        }
        if let known = kept(list.id, mentionsScope: list.mentionsScope) { return known }
        let outer = beginReading()
        var found: Set<ShapeID> = []
        do throws(EvaluationStop) {
            for item in list.items { found.formUnion(try matches(item, among: candidates)) }
        } catch {
            endReading(outer)
            throw error
        }
        keep(found, for: list.id, mentionsScope: list.mentionsScope, reading: endReading(outer))
        return found
    }

    /// What a node matches among the candidates: among every shape, worked out once per query.
    func matches(_ node: PlanNode, among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        guard case .all = candidates else { return try evaluate(node, among: candidates) }
        if let known = kept(node.id, mentionsScope: node.mentionsScope) { return known }
        let outer = beginReading()
        let found: Set<ShapeID>
        do throws(EvaluationStop) {
            found = try evaluate(node, among: candidates)
        } catch {
            endReading(outer)
            throw error
        }
        keep(found, for: node.id, mentionsScope: node.mentionsScope, reading: endReading(outer))
        return found
    }

    /// What one of a plan's anchors matches among the candidates, worked out by itself: as it is where it stands in the plan.
    func matches(_ anchor: StandingAnchor, among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        func matched() throws(EvaluationStop) -> Set<ShapeID> {
            switch anchor.shapes {
            case .list(let list): try matches(list, among: candidates)
            case .node(let node): try matches(node, among: candidates)
            }
        }
        return anchor.isAsDrawn ? try readingAsDrawn(matched) : try matched()
    }

    /// What `body` answers with every edge read as it was drawn, whatever view the answer is worked out in.
    private func readingAsDrawn(_ body: () throws(EvaluationStop) -> Set<ShapeID>) throws(EvaluationStop) -> Set<ShapeID> {
        let outer = snapshot
        snapshot = outer.reading(.literal)
        defer { snapshot = outer }
        return try body()
    }

    /// What a node or list matched among every shape, if it has been worked out for this request, or,
    /// when it mentions no word bound per request, for an earlier one of the batch with the same plan and view.
    func kept(_ id: PlanNodeID, mentionsScope: Bool) -> Set<ShapeID>? {
        if !mentionsScope, let sharing {
            guard let known = sharing[id] else { return nil }
            if let reading, let went = sharingSettings?[id] { reading.absorb(went) }
            return known
        }
        guard let known = sets[id] else { return nil }
        if let reading, let went = settings[id] { reading.absorb(went) }
        return known
    }

    private func keep(_ found: Set<ShapeID>, for id: PlanNodeID, mentionsScope: Bool, reading went: Reading?) {
        if !mentionsScope, sharing != nil {
            // Added to what each later answer of the text went by: each shape once.
            went?.compact()
            sharing?[id] = found
            if let went { sharingSettings?[id] = went }
        } else {
            sets[id] = found
            if let went { settings[id] = went }
        }
    }

    /// Starts what a node matched among every shape going by a reading of its own (for a reader's answer), the outer one
    /// returned to be resumed by `endReading`.
    private func beginReading() -> Reading? {
        guard let outer = reading else { return nil }
        reading = Reading()
        return outer
    }

    /// Ends the reading `beginReading` started, and adds what it went by to the outer one's; the reading it was.
    @discardableResult
    private func endReading(_ outer: Reading?) -> Reading? {
        guard let outer else { return nil }
        let inner = reading
        reading = outer
        if let inner { outer.absorb(inner) }
        return inner
    }

    private func evaluate(_ node: PlanNode, among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        switch node.op {
        case .all:
            return try members(candidates)
        case .kinds(let wanted):
            return try ofKinds(wanted, among: candidates)
        case .title(let folded, _):
            // A few shapes before every name has been read (a standing query's ask): their names alone.
            if case .only(let ids) = candidates, named == nil, everyName == nil, ids.count < QueryBudget.seedFromAnchors {
                let pool = Array(ids)
                try readNames(pool)
                return Set(pool.filter { name($0) == folded })
            }
            return restrict(Set(try titleIndex().shapes(named: folded) ?? []), to: candidates)
        case .id(let id):
            return entry(id) == nil ? [] : restrict([id], to: candidates)
        case .attribute(_, let readers):
            return try attribute(node, readers: readers, among: candidates)
        case .contains(let text):
            return try contains(text, among: candidates)
        case .not(let list):
            let pool = try members(candidates)
            return pool.subtracting(try matches(list, among: candidates))
        case .is(let list):
            return try matches(list, among: candidates)
        case .asDrawn(let list):
            return try readingAsDrawn { () throws(EvaluationStop) -> Set<ShapeID> in try matches(list, among: candidates) }
        case .inside(let list), .ancestorIn(let list):
            let containers = try matches(list, among: .all)
            return try inside(containers, among: candidates)
        case .parentIn(let list):
            let containers = try matches(list, among: .all)
            return try directlyOn(containers, among: candidates)
        case .has(let items):
            return try has(items, among: candidates)
        case .topLevel:
            return topLevel(among: candidates)
        case .currentBoard:
            return onBoard(snapshot.shown, among: candidates)
        case .scope(let word):
            return try bound(word, among: candidates)
        case .edges(let word, let anchor, let second, let types, let part):
            return try edges(word, at: anchor, part: part, and: second, types: types, among: candidates)
        case .relation(_, let anchor, let types, let direction):
            return try adjacent(direction, to: anchor, types: types, among: candidates)
        case .fileRelation(let word, let anchor):
            let anchors = try matches(anchor, among: .all)
            return try related(word, to: anchors, among: candidates)
        case .dangling(let types):
            return try dangling(types, among: candidates)
        case .pseudo(let word):
            return try pseudo(word, among: candidates)
        case .textPseudo(let key, _, _):
            return try pseudo(key, among: candidates)
        case .and(let nodes):
            return try allOf(nodes, among: candidates)
        }
    }

    /// A compound: each node among what the ones before it matched, cheapest first. One whose first
    /// node finds nothing of its own (no id, name or seeded word) starts from the shapes one of its
    /// other words finds from its anchors, never a walk of every shape (`seed`).
    private func allOf(_ nodes: [PlanNode], among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        var current = candidates, rest = nodes, started: Start?
        if case .all = candidates, let first = rest.first, !finds(first), let seeded = try seed(&rest) {
            current = .only(seeded.shapes)
            started = seeded.start
        }
        var last: Set<ShapeID>?
        for node in rest {
            let found = try matches(node, among: current)
            last = found
            current = .only(found)
            if found.isEmpty { break }
        }
        // Counted once the compound is done, which is kept: a compound stopped for the main actor is worked out again.
        switch started {
        case .anchors?: stats.seeded += 1
        case .places?: stats.seededFromPlaces += 1
        case nil: break
        }
        if let last { return last }
        return try members(current)
    }

    /// Whether a node finds its shapes directly: an id, a name, the shape a request is bound to and
    /// the ends of its connection, a word with seeds.
    private func finds(_ node: PlanNode) -> Bool {
        switch node.op {
        case .id, .title, .scope: true
        case .pseudo(let key), .textPseudo(let key, _, _):
            if case .pseudoClass(let behavior)? = vocabulary.declaration(forKey: key)?.meaning { behavior.seeds != nil } else { false }
        default: false
        }
    }

    /// The anchors of a one-step edge word, of a relation and of a file relation: the shapes it is
    /// found from.
    private func edgeAnchor(of node: PlanNode) -> PlanList? {
        switch node.op {
        case .edges(let word, let list, _, _, _) where Self.oneStep.contains(word): list
        case .relation(_, let list, _, _), .fileRelation(_, let list): list
        default: nil
        }
    }

    /// The anchors of a word that follows edges as far as they go (`:downstream-of`, `:upstream-of`, `:component-of`): what it
    /// reaches from them is found by walking from them, whatever else the compound says. A compound starts from it only where the
    /// anchors are a word bound per request, as it would start from any other word that finds shapes from a few.
    private func reachAnchor(of node: PlanNode) -> PlanList? {
        if case .edges(let word, let list, _, _, _) = node.op, !Self.oneStep.contains(word) { list } else { nil }
    }

    /// The places a containment word names: a space, `>` and `:inside()`.
    private func placeAnchor(of node: PlanNode) -> PlanList? {
        switch node.op {
        case .parentIn(let list), .inside(let list), .ancestorIn(let list): list
        default: nil
        }
    }

    /// What a compound started from.
    private enum Start {
        /// A word's anchors.
        case anchors
        /// The places a containment word names.
        case places
    }

    /// The matches among every shape of the word a compound starts from, taken out of `rest`; nil
    /// (and `rest` as it was) when no word of it can. In the order tried:
    /// - a word anchored at a word bound per request, the one with the fewest anchors first: the
    ///   anchors are one shape or the ends of its connection, found without a walk, and the word is
    ///   found from them whatever else the compound says (a word that follows edges as far as they
    ///   go too: it walks from them);
    /// - the first one-step edge word, when its anchors are fewer than `QueryBudget.seedFromAnchors`;
    /// - a containment word whose places are as few, the fewest first, when what they hold is no more
    ///   than a share of the shapes (`QueryBudget.seedListsOneIn`): a place that holds nearly every
    ///   shape is not listed to test the few a compound's other words leave.
    private func seed(_ rest: inout [PlanNode]) throws(EvaluationStop) -> (shapes: Set<ShapeID>, start: Start)? {
        var bound: [(index: Int, anchors: Int)] = [], places: [Int] = [], first: Int?
        for (index, node) in rest.enumerated() {
            if let anchor = edgeAnchor(of: node) ?? placeAnchor(of: node) ?? reachAnchor(of: node), anchor.mentionsScope {
                bound.append((index, try matches(anchor, among: .all).count))
            } else if edgeAnchor(of: node) != nil {
                first = first ?? index
            } else if placeAnchor(of: node) != nil {
                places.append(index)
            }
        }
        for (index, anchors) in bound.sorted(by: { ($0.anchors, $0.index) < ($1.anchors, $1.index) }) where anchors < QueryBudget.seedFromAnchors {
            if let found = try seeded(rest[index]) {
                rest.remove(at: index)
                return found
            }
        }
        if let index = first, let anchor = edgeAnchor(of: rest[index]), try matches(anchor, among: .all).count < QueryBudget.seedFromAnchors,
           let found = try seeded(rest[index]) {
            rest.remove(at: index)
            return found
        }
        var fewest: [(index: Int, anchors: Int)] = []
        for index in places {
            guard let anchor = placeAnchor(of: rest[index]) else { continue }
            fewest.append((index, try matches(anchor, among: .all).count))
        }
        for (index, anchors) in fewest.sorted(by: { ($0.anchors, $0.index) < ($1.anchors, $1.index) }) where anchors < QueryBudget.seedFromAnchors {
            if let found = try seeded(rest[index]) {
                rest.remove(at: index)
                return found
            }
        }
        return nil
    }

    /// What an edge word matches among every shape, from its anchors, or what a containment word
    /// matches, listed from the tree; nil for a containment word that holds more than a share of the
    /// shapes.
    private func seeded(_ node: PlanNode) throws(EvaluationStop) -> (shapes: Set<ShapeID>, start: Start)? {
        guard let places = placeAnchor(of: node) else { return (try matches(node, among: .all), .anchors) }
        if let known = kept(node.id, mentionsScope: node.mentionsScope) { return (known, .places) }
        let limit = snapshot.file.shapeCount / QueryBudget.seedListsOneIn
        let outer = beginReading()
        let listed: Set<ShapeID>?
        do throws(EvaluationStop) {
            let containers = try matches(places, among: .all)
            if case .parentIn = node.op {
                listed = try held(by: containers, directly: true, upTo: limit)
            } else {
                listed = try held(by: containers, directly: false, upTo: limit)
            }
        } catch {
            endReading(outer)
            throw error
        }
        // A place that holds too many is not listed: what its listing read is not what the answer went by.
        guard let listed else {
            if outer != nil { reading = outer }
            return nil
        }
        keep(listed, for: node.id, mentionsScope: node.mentionsScope, reading: endReading(outer))
        return (listed, .places)
    }

    private static let oneStep: Set<Word> = [.edgeTo, .edgeFrom, .connectedTo, .startsAt, .endsAt, .startOf, .endOf, .between]

    // MARK: Kinds, attributes, text, words

    private func ofKinds(_ wanted: Set<ShapeKind>, among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        var found: Set<ShapeID> = []
        for id in try pool(candidates) {
            try tick()
            if let kind = entry(id)?.record.kind, wanted.contains(kind) { found.insert(id) }
        }
        return found
    }

    /// `[name op value]`: the reader for each candidate's kind, if it has one, reading the property
    /// (its text through its format) or the name, and testing it.
    private func attribute(_ node: PlanNode, readers: [AttributeReader], among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        guard case .attribute(let attribute, _) = node.op else { return [] }
        var readerOf: [ShapeKind: Int] = [:]
        for (index, reader) in readers.enumerated() {
            for kind in reader.kinds { readerOf[kind] = index }
        }
        let pool = try self.pool(candidates)
        if readers.contains(where: { $0.source == .names }) {
            var named: [ShapeID] = []
            for id in pool {
                if let kind = entry(id)?.record.kind, let index = readerOf[kind], readers[index].source == .names { named.append(id) }
            }
            try readNames(named)
        }
        // A test that reads a value as the name of the shape it names (an endpoint's body, its type note's name now) reads those names first.
        var named: [ShapeID] = []
        for id in pool {
            guard let entry = entry(id), let index = readerOf[entry.record.kind], case .property(let shape) = readers[index].source,
                  case .path(let path) = readers[index].test.comparison, path.namedBy != nil else { continue }
            named += path.namedShapes(in: value(attribute, of: entry, shape: shape))
        }
        if !named.isEmpty {
            for id in named { reading?.note(id) }
            try readNames(named)
        }
        // A path into the attribute shapes show more of than they hold reads what they show.
        let isPath = readers.contains { if case .path = $0.test.comparison { true } else { false } }
        if isPath, showsMembers(of: attribute) { try readShown(of: pool.filter { id in entry(id).map { readerOf[$0.record.kind] != nil } ?? false }) }
        var found: Set<ShapeID> = []
        for id in pool {
            try tick()
            guard let entry = entry(id), let index = readerOf[entry.record.kind] else { continue }
            let reader = readers[index]
            switch reader.source {
            case .names:
                if reader.test.holds(name: name(id)) { found.insert(id) }
            case .property(let shape):
                let value = shownValue(attribute, of: entry, shape: shape, isPath: isPath)
                if reader.test.holds(value, shape: shape, names: { self.name($0) }) { found.insert(id) }
            }
        }
        if found.isEmpty {
            for reader in readers where reader.source == .names {
                if case .equals(.text(let wanted)) = reader.test.comparison {
                    let test = EmptyNameTest(name: wanted, ignoringCase: reader.test.ignoringCase)
                    if !emptyNameTests.contains(test) { emptyNameTests.append(test) }
                }
            }
        }
        return found
    }

    /// `:contains("…")`: the name, or any string in the attributes, holds the text, ignoring case.
    /// Derived names are asked only of the shapes nothing else matched.
    private func contains(_ text: String, among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        func holds(_ string: String) -> Bool { string.range(of: text, options: .caseInsensitive) != nil }
        let naming = vocabulary.naming
        var found: Set<ShapeID> = [], later: [ShapeID] = []
        for id in try pool(candidates) {
            try tick()
            guard let entry = entry(id) else { continue }
            let kind = entry.kind
            read.insert(id)
            if kind.names == .named, let name = naming?.named(entry.record), holds(name) {
                found.insert(id)
                continue
            }
            let json = properties(of: entry)
            if kind.readable.contains(where: { attribute in
                json[attribute.name].map { formatted($0, of: id, shape: attribute.shape).containsString(where: holds) } ?? false
            }) {
                found.insert(id)
                continue
            }
            passOver(entry, for: nil)
            if kind.names == .derived { later.append(id) }
        }
        try readNames(later)
        for id in later where name(id).map(holds) ?? false { found.insert(id) }
        return found
    }

    /// A contributed pseudo-class: its seeds, if it has them, else the candidates, each asked
    /// `matches`; those it leaves to the main actor asked `onMain`, in file order, all at once (the
    /// evaluation stops for the verdicts it has not been told).
    private func pseudo(_ word: String, among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        guard case .pseudoClass(let behavior)? = vocabulary.declaration(forKey: word)?.meaning, let prepared = snapshot.words[word] else { return [] }
        // Its seeds are the shapes it may judge, which no shape's record says, so of every shape it is wide; of a few, each is read,
        // one that is no seed too.
        if let reading {
            switch candidates {
            case .all: reading.noteEveryShape()
            case .only(let ids): for id in ids { reading.note(id) }
            }
        }
        var pool: [ShapeID] = []
        if let seeds = behavior.seeds {
            for id in seeds(prepared) where admits(id, candidates) { pool.append(id) }
        } else {
            pool = try self.pool(candidates)
        }
        var found: Set<ShapeID> = [], ask: [ShapeID] = []
        for id in pool {
            try tick()
            guard let entry = entry(id) else { continue }
            reading?.noteEdges(of: id)
            noteEnds(ofEdgesCarriedBy: id)
            switch behavior.matches(QueryShape(record: entry.record, board: entry.board, topology: snapshot.topology), prepared) {
            case .yes: found.insert(id)
            case .no: break
            case .onMain: ask.append(id)
            }
        }
        guard behavior.onMain != nil else { return found }
        let known = told[word] ?? [:]
        var missing: [ShapeID] = [], noted: Set<ShapeID> = []
        for id in ask {
            if let holds = known[id] {
                if holds { found.insert(id) }
            } else if noted.insert(id).inserted {
                missing.append(id)
            }
        }
        guard missing.isEmpty else { throw stop(asking: MainAsk(.verdicts(word: word), of: try inFileOrder(missing))) }
        return found
    }

    /// A shape's properties as JSON (`propertiesJSON`), each that isn't read as it is kept as its owner reads it; written once per query.
    private func properties(of entry: Entry) -> JSONObject {
        let id = entry.record.id
        if let known = encoded[id] { return known }
        stats.recordsEncoded += 1
        var json = entry.record.propertiesJSON ?? [:]
        for reading in entry.kind.readings { json[reading.attribute] = json[reading.attribute].flatMap(reading.read) }
        if let live = entry.kind.live {
            let said = live.reading(of: entry.record)
            for (name, value) in said.values where entry.kind.liveNames.contains(name) && value != .null { json[name] = value }
            if said.missing != nil || !said.partly.isEmpty {
                // What the kind keeps under the same name stands in for one that isn't known.
                let names = entry.kind.liveNames.filter { said.values[$0] != nil || json[$0] == nil }
                unsaid[id] = (Dictionary(uniqueKeysWithValues: names.compactMap { name in said.why(name).map { (name, $0) } }), said.missing)
            }
        }
        encoded[id] = json
        return json
    }

    /// Notes a shape whose live value `attribute` isn't known, or not all of it, once its properties are read and that was asked of it. Nil
    /// for whatever it says: only one none of whose are known is noted then.
    private func passOver(_ entry: Entry, for attribute: String?) {
        let id = entry.record.id
        guard let unsaid = unsaid[id], let why = attribute.map({ unsaid.byName[$0] }) ?? unsaid.whole else { return }
        passedOver[id] = why
        reading?.noteMissing(id, why)
    }

    /// A property's value as it reads, its text (or its items') through its media type's format.
    private func value(_ attribute: String, of entry: Entry, shape: KindSchema.PropertyShape) -> JSONValue? {
        properties(of: entry)[attribute].map { formatted($0, of: entry.record.id, shape: shape) }
    }

    /// Whether shapes show more members of an attribute than they hold, which a path into it reads (`readShown` first).
    func showsMembers(of attribute: String) -> Bool { attribute == vocabulary.shown?.attribute && snapshot.shownValues != nil }

    /// An attribute's value as a test reads it: what the shape holds, with what it shows that it doesn't; noted as read, and as passed over
    /// where nobody has said it.
    func shownValue(_ attribute: String, of entry: Entry, shape: KindSchema.PropertyShape, isPath: Bool) -> JSONValue? {
        let id = entry.record.id
        read.insert(id)
        var value = value(attribute, of: entry, shape: shape)
        if isPath, showsMembers(of: attribute), let more = shownValues[id], !more.isEmpty {
            value = .object((value?.objectValue ?? [:]).filter { $0.value != .null }.merging(more) { typed, _ in typed })
        } else if value == nil, let shown = vocabulary.shown, vocabulary.shownProperties[attribute] != nil, let prepared = snapshot.shownValues {
            // A property a shape holds none of, and shows: what a plugin worked out.
            value = shown.property(entry.record, prepared, attribute).map { formatted($0, of: id, shape: shape) }
        }
        passOver(entry, for: attribute)
        return value
    }

    private func formatted(_ value: JSONValue, of id: ShapeID, shape: KindSchema.PropertyShape) -> JSONValue {
        switch shape {
        case .string(_, let mediaType?, _):
            guard let text = value.stringValue, let read = reader(mediaType, of: id) else { return value }
            return .string(read(text))
        case .array(.string(_, let mediaType?, _)):
            guard case .array(let items) = value, let read = reader(mediaType, of: id) else { return value }
            return .array(items.map { item in item.stringValue.map { .string(read($0)) } ?? item })
        default:
            return value
        }
    }

    /// How a shape's text of a media type reads, with what its format took; nil for text read as stored.
    private func reader(_ mediaType: String, of id: ShapeID) -> ((String) -> String)? {
        guard let format = vocabulary.textFormats[mediaType], let prepared = snapshot.formats[mediaType] else { return nil }
        return { format.read($0, id, prepared) }
    }

    // MARK: Containment

    /// The shapes `id` is inside, the nearest first, as Topology has them: the containers it's in on
    /// its board (frames), then its board's owner, the containers that one is in, and so on up. A
    /// container's and a board's are worked out once, so a shape's cost a lookup.
    func ancestors(_ id: ShapeID) -> [ShapeID] {
        let chain = containers(of: id)
        // Each is a place read: it, and every shape it is inside.
        if reading != nil {
            notePlace(of: id)
            for holder in chain { notePlace(of: holder) }
        }
        return chain
    }

    /// Notes a shape whose place is read, and the container its record says it is in, which may be no shape that holds any now.
    private func notePlace(of id: ShapeID) {
        guard let reading else { return }
        if let container = entry(id)?.record.container { reading.note(container) }
    }

    private func containers(of id: ShapeID) -> [ShapeID] {
        guard let entry = entry(id) else { return snapshot.topology.ancestors(of: id) }
        guard let container = snapshot.topology.container(of: entry.record, on: entry.board) else { return ancestors(of: entry.board) }
        return ancestors(heldBy: container, on: entry.board)
    }

    /// The shapes a shape `container` holds is inside, the nearest first: the container, the
    /// containers it's in on `board`, then the board's: worked out once per container, going up only
    /// as far as a container worked out already. Containers on a board never go round (reading breaks
    /// a loop), but the walk up stops after as many as the board holds all the same.
    private func ancestors(heldBy container: ShapeID, on board: BoardID) -> [ShapeID] {
        if let known = holding[container] { return known }
        var unknown: [ShapeID] = [], current: ShapeID? = container, above: [ShapeID]?
        let most = snapshot.file[board].shapes.count
        while let next = current {
            if let known = holding[next] {
                above = known
                break
            }
            unknown.append(next)
            guard unknown.count <= most, let record = entry(next)?.record else { break }
            current = snapshot.topology.container(of: record, on: board)
        }
        var chain = above ?? ancestors(of: board)
        for holder in unknown.reversed() {
            chain = [holder] + chain
            holding[holder] = chain
        }
        return chain
    }

    /// The shapes a board of the query's range is inside, the nearest first: its owner, the
    /// containers that one is in on its board, and so on up; worked out once per board, going up only
    /// as far as a board worked out already. Every owner on the way up is in the range, since a board
    /// the app can show has every owner above it.
    private func ancestors(of board: BoardID) -> [ShapeID] {
        if let known = ancestry[board] { return known }
        var unknown: [BoardID] = [], current = board, above: [ShapeID] = []
        while let owner = current.owner {
            if let known = ancestry[current] {
                above = known
                break
            }
            unknown.append(current)
            // A board no shape of the range owns is Topology's to answer (nothing, for the query).
            guard let next = entry(owner)?.board, unknown.count <= snapshot.file.children.count else {
                above = snapshot.topology.ancestors(of: owner)
                break
            }
            current = next
        }
        for board in unknown.reversed() {
            guard let owner = board.owner else { continue }
            // Its owner, then what the owner is inside: its containers and its own board's.
            if let place = entry(owner), let container = snapshot.topology.container(of: place.record, on: place.board) {
                above = [owner] + ancestors(heldBy: container, on: place.board)
            } else {
                above = [owner] + above
            }
            ancestry[board] = above
        }
        return ancestry[board] ?? []
    }

    /// Those of `containers` whose kinds can hold shapes: the rest have nothing inside them, and
    /// asking Topology about each would cost its depth.
    private func holders(among containers: Set<ShapeID>) -> Set<ShapeID> {
        let kinds = snapshot.topology.containerKinds
        return containers.filter { entry($0).map { kinds.contains($0.record.kind) } ?? false }
    }

    /// Every shape the containers hold, directly or at any depth, listed from the tree; nil once it is
    /// more than `limit`, which is told after a container is listed, so one past it is the most that is wasted.
    private func held(by containers: Set<ShapeID>, directly: Bool, upTo limit: Int) throws(EvaluationStop) -> Set<ShapeID>? {
        let holders = holders(among: containers)
        var found: Set<ShapeID> = []
        // A container inside another is walked with it.
        for holder in holders where directly || !ancestors(holder).contains(where: holders.contains) {
            reading?.note(holder)
            for id in directly ? snapshot.topology.children(of: holder) : snapshot.topology.descendants(of: holder) {
                try tick()
                if entry(id) != nil { found.insert(id) }
            }
            if found.count > limit { return nil }
        }
        return found
    }

    /// Inside some container, at any depth: from the containers' insides for every shape, else from
    /// each candidate's ancestors.
    private func inside(_ containers: Set<ShapeID>, among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        let holders = holders(among: containers)
        guard !holders.isEmpty else { return [] }
        var found: Set<ShapeID> = []
        switch candidates {
        case .all:
            return try held(by: containers, directly: false, upTo: .max) ?? []
        case .only(let ids):
            for id in ids {
                try tick()
                if ancestors(id).contains(where: holders.contains) { found.insert(id) }
            }
        }
        return found
    }

    /// Directly inside a container (what it holds; for one that owns a board, that board's shapes in
    /// no container): from what's directly inside each container for every shape, else from each
    /// candidate's parent.
    private func directlyOn(_ containers: Set<ShapeID>, among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        var found: Set<ShapeID> = []
        switch candidates {
        case .all:
            return try held(by: containers, directly: true, upTo: .max) ?? []
        case .only(let ids):
            for id in ids {
                try tick()
                if let parent = ancestors(id).first, containers.contains(parent) { found.insert(id) }
            }
        }
        return found
    }

    /// `:has(…)`: what each item matches, anywhere, and the shapes it's inside (or directly inside,
    /// after `>`).
    private func has(_ items: [PlanHasItem], among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        var found: Set<ShapeID> = []
        for item in items {
            for id in try matches(item.node, among: .all) {
                try tick()
                if item.child {
                    if let parent = ancestors(id).first { found.insert(parent) }
                } else {
                    found.formUnion(ancestors(id))
                }
            }
        }
        return restrict(found, to: candidates)
    }

    /// Inside nothing: on the top board, in no container.
    private func topLevel(among candidates: Candidates) -> Set<ShapeID> {
        let topology = snapshot.topology
        switch candidates {
        case .all:
            reading?.noteEveryShape()
            return Set(snapshot.file.root.shapes.lazy.filter {
                !$0.isOpaque && self.kinds[$0.kind] != nil && topology.container(of: $0, on: .root) == nil
            }.map(\.id))
        case .only(let ids):
            if reading != nil { for id in ids { notePlace(of: id) } }
            return ids.filter(topology.isTopLevel)
        }
    }

    /// On one board (the one shown), in a container or not.
    private func onBoard(_ board: BoardID, among candidates: Candidates) -> Set<ShapeID> {
        switch candidates {
        case .all:
            reading?.noteEveryShape()
            return Set(snapshot.file[board].shapes.lazy.filter { !$0.isOpaque && self.kinds[$0.kind] != nil }.map(\.id))
        case .only(let ids):
            if let reading { for id in ids { reading.note(id) } }
            return ids.filter { snapshot.file.board(containing: $0) == board }
        }
    }

    // MARK: Edges

    /// Whether a part of a shape stands alone, as its kind says off the main actor (`registrar.queryPartNames`): a stand-in drawn
    /// with the rows of what it stands for, as that does.
    func standsAlone(_ part: PartID, of shape: ShapeID) -> Bool {
        let address = PartAddress(shape, part: part)
        if let known = alone[address] { return known }
        let stands = entry(shape).flatMap { vocabulary.standsAlone(part: part, of: $0.record) }
            ?? snapshot.topology.forwards(of: shape).contains { standsAlone(part, of: $0) }
        alone[address] = stands
        return stands
    }

    /// Notes the ends of the edges `id` carries, of the types `types` admits, as they read in the view and as they were drawn.
    /// An edge that changes is told of by its ends, never by what carries it: a stand-in at one may come to stand for another
    /// shape with nothing written of the carrier.
    private func noteEnds(ofEdgesCarriedBy id: ShapeID, types: PlanEdgeTypes = .all) {
        guard let reading else { return }
        for edge in snapshot.topology.edges(carriedBy: id) where types.admits(edge.type) {
            for end in [edge.source, edge.target, edge.literalSource, edge.literalTarget] { reading.noteEdges(of: end) }
        }
    }

    /// The end of an edge that isn't `id`, as `direction` reads it from `id`: the target of one going
    /// out, the source of one coming in; `id` itself for an edge from `id` to `id`.
    private static func far(_ edge: Edge, from id: ShapeID, _ direction: EdgeDirection) -> ShapeID {
        switch direction {
        case .outgoing: edge.target
        case .incoming: edge.source
        case .either: edge.source == id ? edge.target : edge.source
        }
    }

    /// Whether an edge between some candidates and some anchors is cheaper to look for from the candidates: each side by what
    /// reading one of its shapes costs. Either finds the same, and one shape may be what ten thousand arrows point at (the type
    /// of every order). Costs the smaller side, and no more of the other than it takes to cost as much.
    private func isCheaper(from candidates: Set<ShapeID>, _ cost: (ShapeID) -> Int, than anchors: Set<ShapeID>, _ anchorCost: (ShapeID) -> Int) -> Bool {
        let startsWithCandidates = candidates.count <= anchors.count
        let (few, many) = startsWithCandidates ? (candidates, anchors) : (anchors, candidates)
        let (fewCost, manyCost) = startsWithCandidates ? (cost, anchorCost) : (anchorCost, cost)
        let least = few.reduce(0) { $0 + 1 + fewCost($1) }
        guard many.count < least else { return startsWithCandidates }
        var other = 0
        for id in many {
            other += 1 + manyCost(id)
            if other >= least { return startsWithCandidates }
        }
        return !startsWithCandidates
    }

    /// What one of the language's edge words matches. Anchored at a row (`#S::part(R)`), a word reads the edges whose end at the
    /// anchor is that row: of `:edge-to` the target's, of `:edge-from` the source's, of a connection read at its ends
    /// (`:start-of`, `:end-of`) the end read. One that follows edges as far as they go starts at the row.
    private func edges(_ word: Word, at anchor: PlanList, part: PartID?, and second: PlanList?, types: PlanEdgeTypes,
                       among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        switch word {
        case .edgeTo: return try adjacent(.outgoing, to: anchor, part: part, types: types, among: candidates)
        case .edgeFrom: return try adjacent(.incoming, to: anchor, part: part, types: types, among: candidates)
        case .connectedTo: return try adjacent(.either, to: anchor, part: part, types: types, among: candidates)
        case .downstreamOf: return try reached(.outgoing, from: anchor, part: part, types: types, among: candidates)
        case .upstreamOf: return try reached(.incoming, from: anchor, part: part, types: types, among: candidates)
        default: break
        }
        let anchors = try matches(anchor, among: .all), place = steppedFrom(anchor)
        /// Whether a connection whose end at an anchor is at `row` counts.
        func counts(_ row: PartID?) -> Bool {
            if let part { return row == part }
            return place.map { follows(row, from: $0, readRows: readRows) } ?? true
        }
        switch word {
        case .componentOf: return restrict(try component(of: anchors, types: types), to: candidates)
        case .startsAt:
            return try connections(from: anchors, at: place, .outgoing, types: types, among: candidates) { anchors.contains($0.source) && counts($0.sourcePart) }
        case .endsAt:
            return try connections(from: anchors, at: place, .incoming, types: types, among: candidates) { anchors.contains($0.target) && counts($0.targetPart) }
        case .startOf, .endOf:
            let direction: EdgeDirection = word == .startOf ? .outgoing : .incoming
            if let place { return try steps(among: candidates) { forEachEnd(of: place.shape, direction, types: types, $0) } }
            return try ends(of: anchors, direction, types: types, among: candidates) { edge in
                part == nil || (word == .startOf ? edge.sourcePart : edge.targetPart) == part
            }
        case .between:
            guard let second else { return [] }
            let others = try matches(second, among: .all)
            return try connections(from: anchors, at: place, .either, types: types, among: candidates) { edge in
                (anchors.contains(edge.source) && counts(edge.sourcePart) && others.contains(edge.target))
                    || (others.contains(edge.source) && anchors.contains(edge.target) && counts(edge.targetPart))
            }
        default:
            return []
        }
    }

    /// The place a word anchored at `anchor` reads its edges from as a walk there does (`LayeredWalk`): the one the request is
    /// bound to, where the anchor is `:scope` and nothing else, and the request is bound to a row or goes by where those edges
    /// come in. Nil for any other, which reads the edges of the shapes its anchor matches.
    private func steppedFrom(_ anchor: PlanList) -> PartAddress? {
        guard anchor.isScope, let scope, scope.part != nil || arrivals != nil, entry(scope.shape) != nil else { return nil }
        return scope
    }

    /// The shapes some edges followed from the scope lead to, and where each comes in kept, if the answer goes by it.
    private func steps(among candidates: Candidates,
                       _ each: ((PartAddress, _ alongReadRow: Bool) -> Void) throws(EvaluationStop) -> Void) throws(EvaluationStop) -> Set<ShapeID> {
        var found: Set<ShapeID> = []
        try each { place, alongReadRow in
            guard admits(place.shape, candidates), entry(place.shape) != nil else { return }
            found.insert(place.shape)
            if let known = arrivals?[place], known || !alongReadRow { return }
            arrivals?[place] = alongReadRow
        }
        return found
    }

    /// Shapes with an edge, as `direction` reads it from them, to what `anchor` matches (`.outgoing`: the
    /// shape → the anchor; `.incoming`: the anchor → the shape), at `part` of it if it names one: from the
    /// candidates' own edges when there are fewer to read than the anchors', else from the anchors'.
    private func adjacent(_ direction: EdgeDirection, to anchor: PlanList, part: PartID? = nil, types: PlanEdgeTypes,
                          among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        // To any shape at all (`*`), a few candidates are each asked for an edge of their own: every shape is walked for none of them.
        // A reader's answer goes by what its anchors matched, so for one the anchor is worked out.
        if case .only(let ids) = candidates, anchor.isEveryShape, part == nil, reading == nil {
            var found: Set<ShapeID> = []
            for id in ids {
                try tick()
                if snapshot.topology.hasEdges(of: id, direction, types: types.filter, where: { entry(Self.far($0, from: id, direction)) != nil }) { found.insert(id) }
            }
            return found
        }
        let anchors = try matches(anchor, among: .all)
        if let place = steppedFrom(anchor) {
            reading?.noteEdges(of: place.shape)
            return try steps(among: candidates) { forEachStep(from: place, readRows: readRows, direction.reversed, types: types.filter, $0) }
        }
        let topology = snapshot.topology, filter = types.filter
        var found: Set<ShapeID> = []
        if case .only(let ids) = candidates, isCheaper(from: ids, topology.carrierCount, than: anchors, topology.carrierCount) {
            for id in ids {
                try tick()
                reading?.noteEdges(of: id)
                if topology.hasEdges(of: id, direction, types: filter, where: {
                    anchors.contains(Self.far($0, from: id, direction)) && (part == nil || $0.otherPart(from: id, direction) == part)
                }) {
                    found.insert(id)
                }
            }
            return found
        }
        let reverse = direction.reversed
        for anchor in anchors {
            try tick()
            reading?.noteEdges(of: anchor)
            for edge in topology.edges(of: anchor, reverse, types: filter) where part == nil || edge.part(at: anchor, reverse) == part {
                let shape = Self.far(edge, from: anchor, reverse)
                if admits(shape, candidates), entry(shape) != nil { found.insert(shape) }
            }
        }
        return found
    }

    /// The shapes related to an anchor by a relation answered from a fact of the file (`:is-a(S)`):
    /// those the plugin's `related` lists the anchor among, and, when the relation is transitive,
    /// those related to any of those, however far. Worked backward from the anchors over the
    /// relation read forward once, breadth first, each shape once: a cycle ends where it began,
    /// and a shape in one is related to itself.
    private func related(_ word: String, to anchors: Set<ShapeID>, among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        guard case .fileRelation(let relation)? = vocabulary.contributedWords[word]?.meaning, let prepared = snapshot.words[word] else { return [] }
        // What a relation says of a shape is its record's and the fact's; of every shape, it says it of them all.
        switch candidates {
        case .all: reading?.noteEveryShape()
        case .only(let ids): if let reading { for id in ids { reading.note(id) } }
        }
        // A few candidates, and the relation not read backward yet: each followed forward from itself,
        // so the shapes no candidate leads to are never read (a standing query's ask of a commit's shapes).
        if case .only(let ids) = candidates, ids.count < QueryBudget.relatedForward, reversedRelations[word] == nil {
            return try relatedForward(ids, relation, prepared, to: anchors)
        }
        let back = try reversed(word, relation, prepared)
        var found: Set<ShapeID> = []
        var level = Array(anchors)
        while !level.isEmpty {
            var next: [ShapeID] = []
            for shape in level {
                try tick()
                for before in back[shape] ?? [] where found.insert(before).inserted { next.append(before) }
            }
            level = relation.transitive ? next : []
        }
        return restrict(found, to: candidates).filter { entry($0) != nil }
    }

    /// Those of `ids` related to an anchor: each followed forward (`related`), breadth first, each
    /// shape once, as far as the relation goes (one step for one that isn't transitive). The same
    /// shapes the relation read backward from the anchors finds among them.
    private func relatedForward(_ ids: Set<ShapeID>, _ relation: ContributedFileRelation, _ prepared: any Sendable,
                                to anchors: Set<ShapeID>) throws(EvaluationStop) -> Set<ShapeID> {
        var found: Set<ShapeID> = []
        for id in ids where entry(id) != nil {
            var seen: Set<ShapeID> = [], level = [id]
            walk: while !level.isEmpty {
                var next: [ShapeID] = []
                for shape in level {
                    try tick()
                    for other in relation.related(shape, prepared) where seen.insert(other).inserted {
                        if anchors.contains(other) {
                            found.insert(id)
                            break walk
                        }
                        next.append(other)
                    }
                }
                level = relation.transitive ? next : []
            }
        }
        return found
    }

    /// A file relation read forward for every shape that has any, as each shape's relatives
    /// reversed: for a shape, those related to it directly. Once per query and word.
    private func reversed(_ word: String, _ relation: ContributedFileRelation, _ prepared: any Sendable) throws(EvaluationStop) -> [ShapeID: [ShapeID]] {
        if let known = reversedRelations[word] { return known }
        var back: [ShapeID: [ShapeID]] = [:]
        for shape in relation.seeds(prepared) {
            try tick()
            for other in relation.related(shape, prepared) { back[other, default: []].append(shape) }
        }
        reversedRelations[word] = back
        return back
    }

    /// What a path of one edge or more, each followed as `direction` says, reaches from what `anchor`
    /// matches (from `part` of it, if it names one): an anchor only if such a path leads back to it. The
    /// layered walk every transitive word goes by (`LayeredWalk`), each place stepped from once; every
    /// end an edge leads to is reached, the walk's own hops (an anchor's edge to another anchor is
    /// within a hop) unused.
    private func reached(_ direction: EdgeDirection, from anchor: PlanList, part: PartID?, types: PlanEdgeTypes,
                         among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        let place = steppedFrom(anchor), starts = try matches(anchor, among: .all).map { PartAddress($0, part: place?.part ?? part) }
        func walked(_ body: (PartAddress, _ alongReadRow: Bool) -> Void) throws(EvaluationStop) {
            var walk = LayeredWalk(starts: starts)
            repeat {
                for at in walk.frontier {
                    let from = walk.met[at].place
                    try tick()
                    reading?.noteEdges(of: from.shape)
                    forEachStep(from: from, readRows: walk.followsReadRows(of: from), direction, types: types.filter) { to, alongReadRow in
                        guard entry(to.shape) != nil else { return }
                        walk.meet(to, alongReadRow: alongReadRow)
                        body(to, alongReadRow)
                    }
                }
            } while walk.advance()
        }
        if place != nil { return try steps(among: candidates, walked) }
        var reached: Set<ShapeID> = []
        try walked { to, _ in reached.insert(to.shape) }
        return restrict(reached, to: candidates)
    }

    /// `:component-of`: what a path of one edge or more, either way, joins to an anchor other than
    /// itself: every shape in an anchor's component but that anchor, and an anchor only if another
    /// is in its component.
    private func component(of anchors: Set<ShapeID>, types: PlanEdgeTypes) throws(EvaluationStop) -> Set<ShapeID> {
        let topology = snapshot.topology, filter = types.filter
        var component: [ShapeID: Int] = [:], anchorsIn: [Int] = []
        for start in anchors where component[start] == nil {
            let number = anchorsIn.count
            anchorsIn.append(0)
            component[start] = number
            var queue = [start], next = 0
            while next < queue.count {
                let shape = queue[next]
                next += 1
                try tick()
                if anchors.contains(shape) { anchorsIn[number] += 1 }
                reading?.noteEdges(of: shape)
                for edge in topology.edges(of: shape, .either, types: filter) {
                    let other = Self.far(edge, from: shape, .either)
                    guard other != shape, component[other] == nil, entry(other) != nil else { continue }
                    component[other] = number
                    queue.append(other)
                }
            }
        }
        var found: Set<ShapeID> = []
        for (shape, number) in component where !anchors.contains(shape) || anchorsIn[number] > 1 { found.insert(shape) }
        return found
    }

    /// Connections (shapes that carry an edge in slot `""`: an arrow) whose own edge `runs` says
    /// yes to: from the candidates' carried edges when there are fewer to read than the anchors' own,
    /// else from those (`direction` from the anchor; from `place`, where the one anchor is a place of a
    /// walk), their carriers.
    private func connections(from anchors: Set<ShapeID>, at place: PartAddress?, _ direction: EdgeDirection, types: PlanEdgeTypes,
                             among candidates: Candidates, where runs: (Edge) -> Bool) throws(EvaluationStop) -> Set<ShapeID> {
        let topology = snapshot.topology
        func counts(_ edge: Edge) -> Bool { types.admitsConnection(edge) && runs(edge) }
        var found: Set<ShapeID> = []
        if case .only(let ids) = candidates, isCheaper(from: ids, { _ in 1 }, than: anchors, topology.carrierCount) {
            for id in ids {
                try tick()
                reading?.note(id)
                noteEnds(ofEdgesCarriedBy: id, types: types)
                if topology.edges(carriedBy: id).contains(where: counts) { found.insert(id) }
            }
            return found
        }
        for anchor in anchors {
            try tick()
            reading?.noteEdges(of: anchor)
            for edge in edges(around: place ?? PartAddress(anchor), direction, types: types.filter) where counts(edge) {
                if admits(edge.carrier, candidates), entry(edge.carrier) != nil { found.insert(edge.carrier) }
            }
        }
        return found
    }

    /// The shapes the anchors, connections (shapes that carry an edge in slot `""`: an arrow), run
    /// from (`.outgoing`: the source of each such edge they carry) or to (`.incoming`: its target):
    /// from the candidates' own edges when there are fewer to read than the anchors carry, else from
    /// those the anchors carry.
    /// A shape with no edge in slot `""` is no connection and has no ends: an arrow with a free end
    /// (it carries none), a note whose text mentions (its edges are in the text's slot).
    private func ends(of anchors: Set<ShapeID>, _ direction: EdgeDirection, types: PlanEdgeTypes,
                      among candidates: Candidates, at end: (Edge) -> Bool = { _ in true }) throws(EvaluationStop) -> Set<ShapeID> {
        let topology = snapshot.topology
        var found: Set<ShapeID> = []
        if case .only(let ids) = candidates, isCheaper(from: ids, topology.carrierCount, than: anchors, { _ in 1 }) {
            for id in ids {
                try tick()
                reading?.noteEdges(of: id)
                if topology.hasEdges(of: id, direction, types: types.filter, where: { types.admitsConnection($0) && anchors.contains($0.carrier) && end($0) }) {
                    found.insert(id)
                }
            }
            return found
        }
        for anchor in anchors {
            try tick()
            reading?.note(anchor)
            noteEnds(ofEdgesCarriedBy: anchor, types: types)
            for edge in topology.edges(carriedBy: anchor) where types.admitsConnection(edge) && end(edge) {
                let end = direction == .incoming ? edge.target : edge.source
                if admits(end, candidates), entry(end) != nil { found.insert(end) }
            }
        }
        return found
    }

    /// A word the request binds: the shape it is bound to as `#<id>` finds it (itself, no forwarding
    /// through a stand-in; nothing if it isn't a shape the query ranges over), and where the
    /// connection it carries starts or ends as `:start-of(#<id>)` and `:end-of(#<id>)` find them, of
    /// every edge type, in the request's edge view: none for a shape that carries no connection.
    /// Nothing for an answer that binds nothing (`QueryPlan.unbound(by:)` refuses those first).
    private func bound(_ word: ScopeWord, among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        guard let shape = scope?.shape, entry(shape) != nil else { return [] }
        switch word {
        case .scope: return restrict([shape], to: candidates)
        case .start: return try ends(of: [shape], .outgoing, types: .all, among: candidates)
        case .end: return try ends(of: [shape], .incoming, types: .all, among: candidates)
        }
    }

    /// Shapes that carry an edge whose far end (an end that isn't the carrier) isn't a shape the
    /// query ranges over: gone, kept aside, or on a board the app can't show.
    private func dangling(_ types: PlanEdgeTypes, among candidates: Candidates) throws(EvaluationStop) -> Set<ShapeID> {
        func dangles(_ edge: Edge) -> Bool {
            types.admits(edge.type)
                && ((edge.source != edge.carrier && entry(edge.source) == nil) || (edge.target != edge.carrier && entry(edge.target) == nil))
        }
        var found: Set<ShapeID> = []
        switch candidates {
        case .all:
            reading?.noteEveryShape()
            for edge in snapshot.topology.edges(ofType: types.filter) {
                try tick()
                if !found.contains(edge.carrier), dangles(edge), entry(edge.carrier) != nil { found.insert(edge.carrier) }
            }
        case .only(let ids):
            for id in ids {
                try tick()
                reading?.note(id)
                noteEnds(ofEdgesCarriedBy: id, types: types)
                if snapshot.topology.edges(carriedBy: id).contains(where: dangles) { found.insert(id) }
            }
        }
        return found
    }

    // MARK: Rows

    /// Rows for the shapes, in the order given: names read first, the shapes', those of the shapes
    /// they're inside and their connections' ends', derived ones together on the main actor.
    private func rows(_ ids: ArraySlice<ShapeID>, properties wanted: QueryRequest.Properties) throws(EvaluationStop) -> [QueryRow] {
        var runs: [ShapeID: [Edge]] = [:], named: [ShapeID] = []
        for id in ids {
            try tick()
            named.append(id)
            named += ancestors(id)
            if let edges = try connection(of: id) {
                runs[id] = edges
                for edge in edges {
                    named += [edge.source, edge.target]
                    if case .forwarded(let source, let target) = edge.origin { named += [source, target].compactMap { $0 } }
                }
            }
        }
        try readNames(named)
        var rows: [QueryRow] = []
        rows.reserveCapacity(ids.count)
        for id in ids {
            try tick()
            guard let entry = entry(id) else { continue }
            let kind = entry.kind
            var row = QueryRow(id: id, kind: entry.record.kind, title: name(id), board: entry.board,
                               inside: ancestors(id).reversed().map(containerName), at: entry.record.box)
            (row.properties, row.cut) = listed(entry, kind: kind, wanted)
            if let edges = runs[id], let first = edges.first {
                row.connection = QueryConnection(type: first.type, from: end(first.source, part: first.sourcePart), to: end(first.target, part: first.targetPart))
                if case .forwarded(let source, let target) = first.origin {
                    row.connection?.via = QueryVia(from: source.map { end($0) }, to: target.map { end($0) })
                    if edges.count > 1 {
                        row.connection?.more = edges.dropFirst().map { QueryPair(from: end($0.source, part: $0.sourcePart), to: end($0.target, part: $0.targetPart)) }
                    }
                }
            }
            if id == snapshot.editing { row.editing = true }
            rows.append(row)
        }
        return rows
    }

    /// What the words the query names say is the matter with each row, asked of the main actor for only
    /// these rows (the evaluation stops for those it has not been told), and set on each that has any:
    /// the words with `problems`, in order of their names.
    private func listProblems(on rows: inout [QueryRow], words: Set<String>) throws(EvaluationStop) {
        let speaking = words.sorted().filter { word in
            if case .pseudoClass(let behavior)? = vocabulary.declaration(forKey: word)?.meaning { behavior.problems != nil } else { false }
        }
        guard !speaking.isEmpty, !rows.isEmpty else { return }
        let known = problemsTold[speaking] ?? [:]
        let missing = rows.map(\.id).filter { known[$0] == nil }
        guard missing.isEmpty else { throw stop(asking: MainAsk(.problems(words: speaking), of: missing)) }
        for index in rows.indices {
            let problems = known[rows[index].id] ?? []
            rows[index].problems = problems.isEmpty ? nil : problems
        }
    }

    /// The members the words the query names add to each row, off the main actor, in the order of the words' names: each
    /// word's, for the shapes of the rows, among the keys it declared; a key an earlier word gave is not given again.
    private func addMembers(to rows: inout [QueryRow], words: Set<String>) {
        typealias Adding = (names: Set<String>, rowMembers: @Sendable (QueryShape, any Sendable) -> [String: JSON], prepared: any Sendable)
        let adding: [Adding] = words.sorted().compactMap { key in
            guard case .pseudoClass(let behavior)? = vocabulary.declaration(forKey: key)?.meaning, let rowMembers = behavior.rowMembers,
                  let prepared = snapshot.words[key] else { return nil }
            return (Set(behavior.memberNames), rowMembers, prepared)
        }
        guard !adding.isEmpty else { return }
        for index in rows.indices {
            guard let entry = entry(rows[index].id) else { continue }
            let shape = QueryShape(record: entry.record, board: entry.board, topology: snapshot.topology)
            var given: [String: JSON] = [:]
            for word in adding {
                for (key, value) in word.rowMembers(shape, word.prepared) where word.names.contains(key) && given[key] == nil { given[key] = value }
            }
            if !given.isEmpty { rows[index].members = given }
        }
    }

    /// What the shapes of the rows show beyond what they hold, off the main actor but for the names it says shapes by.
    private func addShown(to rows: inout [QueryRow]) throws(EvaluationStop) {
        guard let member = vocabulary.shown?.member, snapshot.shownValues != nil, !rows.isEmpty else { return }
        try readShown(of: rows.map(\.id))
        for index in rows.indices {
            guard let more = shownValues[rows[index].id], !more.isEmpty else { continue }
            rows[index].members = (rows[index].members ?? [:]).merging([member: .object(more)]) { given, _ in given }
        }
    }

    /// Reads what each of `ids` shows beyond what it holds (`shownValues`), those not read yet. The shapes it says by name have their
    /// names read together first.
    func readShown<IDs: Sequence>(of ids: IDs) throws(EvaluationStop) where IDs.Element == ShapeID {
        guard let shown = vocabulary.shown, let prepared = snapshot.shownValues else { return }
        var naming: [ShapeID] = [], named: [ShapeID] = []
        for id in ids where shownValues[id] == nil {
            try tick()
            guard let entry = entry(id) else { continue }
            let before = named.count
            let members = shown.members(entry.record, prepared) { named.append($0); return nil }
            if named.count == before { shownValues[id] = members } else { naming.append(id) }
        }
        guard !naming.isEmpty else { return }
        try readNames(named)
        for id in naming {
            try tick()
            if let entry = entry(id) { shownValues[id] = shown.members(entry.record, prepared) { name($0) } }
        }
    }

    /// What the words the query names say the file no longer holds, each id once, in the order of the words' names.
    private func absent(words: Set<String>) -> [QueryAbsent] {
        var found: [QueryAbsent] = [], seen: Set<String> = []
        for key in words.sorted() {
            guard case .pseudoClass(let behavior)? = vocabulary.declaration(forKey: key)?.meaning, let absent = behavior.absent,
                  let prepared = snapshot.words[key] else { continue }
            for item in absent(prepared) where seen.insert(item.id).inserted { found.append(item) }
        }
        return found
    }

    /// An end of a connection, with its name if it has one (read already), and the row of it the edge reaches, by its name, where
    /// its kind names its parts.
    private func end(_ id: ShapeID, part: PartID? = nil) -> QueryEnd {
        QueryEnd(id: id, title: name(id), row: part.flatMap { part in
            entry(id).flatMap { entry in vocabulary.parts[entry.record.kind]?.name(entry.record, part) }.flatMap { $0.isEmpty ? nil : $0 }
        })
    }

    /// What a shape carries in slot `""` as a connection, in the view the query reads: its first
    /// edge as emitted, or, when that was forwarded through a stand-in at an end, every copy of it
    /// (a stand-in for several shapes makes several) in file order, by where they start, then where
    /// they end. Nil for a shape that carries none.
    private func connection(of id: ShapeID) throws(EvaluationStop) -> [Edge]? {
        let carried = snapshot.topology.edges(carriedBy: id)
        guard let first = carried.first(where: \.isConnection) else { return nil }
        guard case .forwarded = first.origin else { return [first] }
        let drawn = first.literal
        var copies = carried.filter { $0.isConnection && $0.literal == drawn }
        guard copies.count > 1 else { return copies }
        var keyed: [(edge: Edge, key: [Int])] = []
        keyed.reserveCapacity(copies.count)
        for edge in copies {
            try tick()
            keyed.append((edge, (snapshot.topology.fileOrderKey(of: edge.source) ?? [.max]) + [-1] + (snapshot.topology.fileOrderKey(of: edge.target) ?? [.max])))
        }
        keyed.sort { $0.key.lexicographicallyPrecedes($1.key) }
        copies = keyed.map(\.edge)
        return copies
    }

    /// What a shape another is inside is called, in a row's `inside`: its name, else, for one that
    /// owns a board, what its kind calls an untitled one's board (the board names point's
    /// placeholder; Boards' own rule, as the path names it), else its kind's label (an untitled
    /// frame's).
    func containerName(_ holder: ShapeID) -> String {
        if let title = name(holder) { return title }
        guard let kind = entry(holder)?.kind else { return holder.description }
        return kind.boardName ?? kind.label
    }

    /// A row's attributes as they read, and those cut: every one the shape has, text cut at
    /// `QueryBudget.cut` characters; only those named, whole; or none.
    private func listed(_ entry: Entry, kind: KindFacts, _ wanted: QueryRequest.Properties) -> (JSONObject?, [String]?) {
        if case .none = wanted { return (nil, nil) }
        let json = properties(of: entry)
        var listed: JSONObject = [:], cut: [String] = []
        for attribute in kind.readable {
            if case .only(let fields) = wanted, !fields.contains(attribute.name) { continue }
            passOver(entry, for: attribute.name)
            guard let raw = json[attribute.name] else { continue }
            var value = formatted(raw, of: entry.record.id, shape: attribute.shape)
            if case .all = wanted {
                let shortened = value.cut(at: QueryBudget.cut)
                value = shortened.value
                if shortened.cut { cut.append(attribute.name) }
            }
            listed[attribute.name] = value
        }
        return (listed, cut.isEmpty ? nil : cut)
    }
}

/// An evaluation's outcome, and what it cost.
struct Performed<Answer: Sendable>: Sendable {
    let outcome: Result<Answer, QueryError>
    let stats: Evaluation.Stats
}

extension PlanEdgeTypes {
    /// Whether an edge of `type` is one the word follows.
    func admits(_ type: EdgeTypeID) -> Bool { types?.contains(type) ?? true }

    /// Whether the edge is a connection the word follows: one its carrier has in slot "" (an arrow's
    /// own, not a mention in a text's slot) of a type it admits.
    func admitsConnection(_ edge: Edge) -> Bool { edge.isConnection && admits(edge.type) }
}

// MARK: Walking a plan

extension PlanList {
    /// Every node in it, each before those inside it.
    func forEachNode(_ body: (PlanNode) -> Void) {
        for item in items { item.forEachNode(body) }
    }

    /// The titles that name what its items match themselves (`"A"`, `"A"[x]`, `:is("A", "B")`), not
    /// what those are inside of or connected to.
    var subjectTitles: [PlanNodeID] {
        items.flatMap(\.subjectTitles)
    }
}

extension PlanNode {
    /// The titles that name what it matches itself: it, a title; the title of an `and` of one; an
    /// `:is`'s and an `:as-drawn`'s items'.
    var subjectTitles: [PlanNodeID] {
        switch op {
        case .title: [id]
        case .and(let nodes): nodes.flatMap { node -> [PlanNodeID] in
            switch node.op {
            case .title, .is, .asDrawn: node.subjectTitles
            default: []
            }
        }
        case .is(let list), .asDrawn(let list): list.subjectTitles
        default: []
        }
    }
}

extension PlanNode {
    /// It, then every node inside it.
    func forEachNode(_ body: (PlanNode) -> Void) {
        body(self)
        switch op {
        case .not(let list), .is(let list), .asDrawn(let list), .inside(let list), .parentIn(let list), .ancestorIn(let list):
            list.forEachNode(body)
        case .has(let items):
            for item in items { item.node.forEachNode(body) }
        case .edges(_, let anchor, let second, _, _):
            anchor.forEachNode(body)
            second?.forEachNode(body)
        case .relation(_, let anchor, _, _), .fileRelation(_, let anchor):
            anchor.forEachNode(body)
        case .and(let nodes):
            for node in nodes { node.forEachNode(body) }
        case .all, .kinds, .title, .id, .attribute, .contains, .topLevel, .currentBoard, .scope, .dangling, .pseudo, .textPseudo:
            break
        }
    }
}
