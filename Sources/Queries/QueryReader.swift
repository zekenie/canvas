import Canvas
import Foundation
import QueryLanguage
import Topology

// A reader: the file as it was taken up, in one main-actor turn, asked stored queries one shape at a time, synchronously, on
// whichever thread holds it, each answer saying what it went by. What an engine that keeps thousands of answers (a
// spreadsheet's cells that ask for shapes) needs to know which of them a change could have moved.
//
// What an answer went by (`QueryTerms.met`) is every shape whose record was tested (those found wanting too), whose edges were
// listed (those that had none too), whose contents or containers were listed, or that stood between two on a walk. For a plan
// whose answer is not wide, any change after which the answer for the same shape differs is one of these, and nothing else:
//
// - a shape the answer met was written, added, removed, or put in another container or on another board;
// - a shape was put in, or taken from, a container the answer met: the one it is directly in, or the owner of its board where
//   it is in none;
// - an edge of a type the plan reads (`QueryPlanReads`), with an end whose edges the answer read (`QueryTerms.edged`), was
//   added, removed or changed, in the view the reader was made for, with what a stand-in stands for forwarded, or as it was
//   drawn, for what stands inside `:as-drawn()`. What carries an edge is no end of it, and Topology tells a change by the ends alone (`TopologyChange.touchedByType`), so where the edges a
//   shape carries were read (what a connection starts or ends at, an edge a word of a plugin's is judged by), their ends are
//   among those, as they read and as they were drawn: a stand-in at one comes to stand for another shape with nothing written
//   of the shape that carries it. A shape met for its record alone (one the text names, whose arrows were each asked whether they
//   lead to it) is no such end: ten thousand arrows may come to it and go with this answer as it was;
// - a fact the plan's words read moved (`QueryFactMarks.moved(since:)`): a word judges a shape by its own record, its place, its
//   edges and the records at the ends of those it carries, and anything else goes through a fact, a type built on another that
//   `:is-a` follows, the groups `:grouped-with` finds mates in, the drawings a word reads, the names mentions show;
// - a name the plan looks shapes up by (`QueryPlanReads.titles`) came to a shape or went from one: every shape's name is
//   read for it, and no shape the answer met says so (`QueryReader.shapes(named:)` has those called so now); or a name it
//   tests (`QueryPlanReads.names`) is worked out of something that moved;
// - a shape was added or removed with an id the plan names (`QueryPlanReads.ids`).
//
// An answer that becomes a refusal is told by the same: the shape it was asked of, those the text names by id, and one shape
// that can hold others for each title standing where a container goes, are met whatever the answer read. A refusal itself says
// nothing of what it went by: a text refused is worth asking again once a shape comes, goes, or is renamed or turned into
// another kind.
//
// Restacking a shape moves it among the answer's `ids` and changes nothing the answer met. What reads every shape (a kind, an
// attribute, text, what is not something, the top level, a word or relation asked of every shape) says which shapes it met
// of none, and the answer is wide.

/// Why a reader couldn't answer, yet or at all.
public enum QueryReaderStop: Error, Sendable {
    /// Something only the main actor can say is missing (a derived name, a word's verdict, a word that takes a text to prepare):
    /// noted, and answered by `answerNow()` or `answer()`.
    case needsMain
    /// The task asking was cancelled.
    case cancelled
    /// The text is refused (a title or an id no shape has: `unknown_title`, `unknown_id`, a scope no shape has, a scope
    /// word with nothing bound), or the file is gone (`board_closed`).
    case refused(QueryError)

    fileprivate init(_ stop: EvaluationStop) {
        switch stop {
        case .needsMain: self = .needsMain
        case .refused(let refusal): self = refusal.reason == .cancelled ? .cancelled : .refused(refusal)
        }
    }
}

/// What a plan matched for a shape, and what that went by (`QueryReader.terms(of:scope:)`).
public struct QueryTerms: Sendable {
    /// The shapes it matches, in file order.
    public let ids: [ShapeID]
    /// The shapes it went by, in no order: each shape whose record, edges, or place (what it holds, what it is inside) was
    /// read, the ends of the edges it carries where those were, and what keeps the text from being refused. Empty when `isWide`.
    public let met: [ShapeID]
    /// Those of `met` whose edges it read, or that are at an end of an edge it read from what carries it: the ones an edge that
    /// comes, goes or changes moves it by.
    public let edged: [ShapeID]
    /// Whether it read every shape, or met more than `QueryBudget.met`: a change to any shape may have moved it.
    public let isWide: Bool
    /// The shapes whose live values it went by and nobody has said yet, or not all of (`LiveReading.why`), with why: it went by what there was.
    public let unanswered: [ShapeID: String]
    /// What the facts its words read said when it was asked.
    public let facts: QueryFactMarks
    /// What each anchor of the plan that was worked out matched among every shape, for `recheck`.
    let anchors: [PlanNodeID: Set<ShapeID>]
}

/// How far the facts a plan's words read had come when a reader took up the file: an answer asked of an earlier reader
/// is told, by `moved(since:)`, that what its words judge by changed.
public struct QueryFactMarks: Sendable, Equatable {
    /// By the word that took each, as the plan keeps it: two words may take one fact at two times (a word that takes a text takes
    /// it when it is prepared).
    fileprivate let revisions: [String: [ObjectIdentifier: Int?]]

    /// Whether any fact has moved since `earlier`, or says nothing of how far it has come (a fact with no revision counts as
    /// moved each time).
    public func moved(since earlier: QueryFactMarks) -> Bool {
        revisions != earlier.revisions || revisions.values.contains { facts in facts.values.contains { $0 == nil } }
    }
}

/// The file as its maker took it up (`QueryState.reader(edges:)`), asked stored queries one shape at a time. Synchronous, on
/// whichever thread holds it; not `Sendable`: handed over whole, and used by one thread at a time. A reader keeps what a node
/// that mentions no scope word matched among every shape, the names the main actor told, and the plans it made, so that asking
/// a thousand shapes one text costs what asking them in a batch does.
///
/// What only the main actor can say (a derived name, a verdict, a word that takes a text) makes a call throw `needsMain`
/// after noting what it needs, all of it a step wants at once; `answerNow()` on the main actor, or `answer()` from anywhere,
/// asks, and the call is made again.
public final class QueryReader {
    private let evaluation: Evaluation
    let vocabulary: QueryVocabulary
    private lazy var titleHeads = vocabulary.titleHeads
    private var plans: [PlanKey: Result<QueryPlan, QueryError>] = [:]
    private var information: [String: PlanInformation] = [:]
    private var closed: QueryError?

    private struct PlanKey: Hashable {
        let text: String
        let names: [String: ShapeID]
        let binding: QueryBinding?
    }

    /// What is worked out of a plan once.
    private struct PlanInformation {
        let anchors: [StandingAnchor]
        let reads: QueryPlanReads
        let judged: JudgedKinds
        /// What its words' facts said, once every word it has is prepared.
        var marks: QueryFactMarks?
    }

    init(evaluation: Evaluation, vocabulary: QueryVocabulary) {
        self.evaluation = evaluation
        self.vocabulary = vocabulary
    }

    /// The file's records, containment and edges, as taken up.
    public var topology: TopologySnapshot { evaluation.snapshot.topology }

    /// The file as taken up.
    public var file: CanvasFile { evaluation.snapshot.file }

    #if DEBUG
    /// How many times a walk of every shape was made (debug builds).
    public var universeWalks: Int { evaluation.stats.universeWalks }
    /// How many compounds started from their anchors' edges, and from what the places a containment word names hold.
    public var seededFromAnchors: Int { evaluation.stats.seeded }
    public var seededFromPlaces: Int { evaluation.stats.seededFromPlaces }
    /// How many derived names the main actor was asked (debug builds).
    public var derivedNamesAsked: Int { evaluation.stats.derivedNames }
    #endif

    // MARK: Plans

    /// A text checked as a stored query is (`QueryState.checkStored`: a word that reads the editor is refused), over the
    /// file as taken up, with `:scope` and the words that follow it allowed where `binding` says so. Each text, once. Made
    /// wherever it is asked: it reads the vocabulary and the file as taken up, never the editor. Whether the shapes it names
    /// are there is not asked here (`check(_:)`). A plan may be asked of a later reader; whether the text has one can change with
    /// the kind of a shape it names by id, and, for a text that names an edge type no plugin declares, with whether an edge of
    /// that type is in the file.
    /// - Parameter names: the shapes its titles mean (`QueryState.bindNames(in:)`), whatever they are called now: a title head
    ///   bound to one is read as that shape while it is in the file, and as written while it isn't.
    public func plan(_ text: String, names: [String: ShapeID] = [:], binding: QueryBinding?) -> Result<QueryPlan, QueryError> {
        let key = PlanKey(text: text, names: names, binding: binding)
        if let known = plans[key] { return known }
        let made: Result<QueryPlan, QueryError>
        do throws(QueryError) {
            made = .success(try resolved(text, names: names, binding: binding))
        } catch {
            made = .failure(error)
        }
        plans[key] = made
        return made
    }

    private func resolved(_ text: String, names: [String: ShapeID], binding: QueryBinding?) throws(QueryError) -> QueryPlan {
        let topology = self.topology
        let plan: QueryPlan
        do throws(QueryError) {
            let written = try SelectorList(parsing: text)
            let list = names.isEmpty ? written : titleHeads.bound(written, by: names) { evaluation.entry($0) != nil }
            // What an answer keeps for a plan it keeps by its text: the one it is read by.
            plan = try QueryPlan(resolving: list, text: list == written ? text : list.canonical, vocabulary: vocabulary,
                                 presentEdgeTypes: topology.presentTypes) { id in
                topology.shape(id).flatMap { $0.isOpaque ? nil : $0.kind }
            }
        } catch {
            throw vocabulary.settled(error, kindOf: { id in topology.shape(id).flatMap { $0.isOpaque ? nil : $0.kind } }, titled: nil, typed: nil)
                .saying(names)
        }
        if let refusal = plan.unbound(by: binding) { throw refusal }
        if let word = plan.editorWords.first { throw .readsTheEditor(word) }
        return plan
    }

    private func information(of plan: QueryPlan) -> PlanInformation {
        if let known = information[plan.text] { return known }
        let made = PlanInformation(anchors: plan.standingAnchors, reads: plan.reads, judged: plan.judgedKinds)
        information[plan.text] = made
        return made
    }

    /// What the words of `plan` read of the file, as it was when this reader took it up: to be compared with an earlier answer's
    /// (`QueryTerms.facts`). The facts of a word that takes a text are known once a call of this reader has prepared it, and count
    /// as moved until then.
    public func factMarks(of plan: QueryPlan) -> QueryFactMarks {
        marks(of: plan)
    }

    /// The marks of a plan, worked out once its words are all prepared (a word that takes a text is, after a call has stopped for it).
    private func marks(of plan: QueryPlan) -> QueryFactMarks {
        let known = information(of: plan)
        if let marks = known.marks { return marks }
        var revisions: [String: [ObjectIdentifier: Int?]] = [:]
        var prepared = true
        for key in known.reads.facts {
            if let taken = evaluation.wordFacts[key] {
                if !taken.isEmpty { revisions[key] = taken }
            } else if !evaluation.isPrepared(key) {
                prepared = false
            }
        }
        let marks = QueryFactMarks(revisions: revisions)
        if prepared { information[plan.text]?.marks = marks }
        return marks
    }

    /// Refuses a plan that names what isn't there, as it would be whichever shape it is asked of: a title or an id no shape has
    /// (`unknown_title`, `unknown_id`), a title where a place goes that only shapes holding none have (`cannot_contain`). For one
    /// that is kept before there is a shape to ask it of. Throws `needsMain` as `terms` does.
    public func check(_ plan: QueryPlan) throws(QueryReaderStop) {
        if let closed { throw .refused(closed) }
        do throws(EvaluationStop) {
            try evaluation.checkNames(of: plan)
        } catch {
            throw QueryReaderStop(error)
        }
    }

    // MARK: Asking

    /// What `plan` matches for `scope` (nil for a plan that binds none), in file order, and what that went by. Throws
    /// `needsMain` when something only the main actor can say is missing, `cancelled`, or a refusal.
    public func terms(of plan: QueryPlan, scope: ShapeID?) throws(QueryReaderStop) -> QueryTerms {
        if let closed { throw .refused(closed) }
        let known = information(of: plan)
        do throws(EvaluationStop) {
            let found = try evaluation.terms(of: plan, anchors: known.anchors, scope: scope)
            return QueryTerms(ids: found.ids, met: found.met, edged: found.edged, isWide: found.isWide, unanswered: found.missing, facts: marks(of: plan), anchors: found.anchors)
        } catch {
            throw QueryReaderStop(error)
        }
    }

    /// Which of `shapes` match `plan` for `scope` now, as of this reader, when nothing but the records of those shapes has
    /// changed since `terms` was asked (of an earlier reader; the others match as they did): each is tested alone. Nil when
    /// something an anchor of the plan matches changed with them (a shape asked leaves an anchor not as it was), or was not
    /// worked out, and when one of them is at an end of an edge another shape carries that a word of the plan may judge by its
    /// ends' records: ask again whole.
    public func recheck(_ shapes: Set<ShapeID>, of plan: QueryPlan, scope: ShapeID?, since terms: QueryTerms) throws(QueryReaderStop) -> Set<ShapeID>? {
        if let closed { throw .refused(closed) }
        // One of them had values nobody had said: the answer is told again whole, with who is still unanswered.
        if !terms.unanswered.isEmpty, shapes.contains(where: { terms.unanswered[$0] != nil }) { return nil }
        let known = information(of: plan)
        do throws(EvaluationStop) {
            return try evaluation.recheck(shapes, of: plan, anchors: known.anchors, judged: known.judged, scope: scope, since: terms.anchors)
        } catch {
            throw QueryReaderStop(error)
        }
    }

    /// What a shape is called, as queries call it (the names point's, folded): nil for none. Throws `needsMain` for a derived
    /// name not asked yet.
    public func name(of shape: ShapeID) throws(QueryReaderStop) -> String? {
        if let closed { throw .refused(closed) }
        do throws(EvaluationStop) {
            return try evaluation.name(of: shape)
        } catch {
            throw QueryReaderStop(error)
        }
    }

    /// The names of `shapes`, the derived ones not asked yet noted together.
    public func names(of shapes: [ShapeID]) throws(QueryReaderStop) -> [String?] {
        if let closed { throw .refused(closed) }
        do throws(EvaluationStop) {
            return try evaluation.names(of: shapes)
        } catch {
            throw QueryReaderStop(error)
        }
    }

    /// The shapes each of `titles` names, as a title head matches them (folded, as `QueryPlanReads.titles` has them), in file
    /// order; one that names none is left out. Every shape's name is read, once a reader.
    public func shapes(named titles: Set<String>) throws(QueryReaderStop) -> [String: [ShapeID]] {
        if let closed { throw .refused(closed) }
        do throws(EvaluationStop) {
            return try evaluation.shapes(named: titles)
        } catch {
            throw QueryReaderStop(error)
        }
    }

    /// The names shapes have that are nearest to one none has, the nearest first: what a refusal of it offers, as data.
    public func names(like title: String, limit: Int = 3) throws(QueryReaderStop) -> [String] {
        if let closed { throw .refused(closed) }
        do throws(EvaluationStop) {
            return try evaluation.names(like: title, limit: limit)
        } catch {
            throw QueryReaderStop(error)
        }
    }

    /// What a shape's live values are, as a query of this reader reads them (`registrar.liveValues`); nil for a shape that isn't there and
    /// for a kind that has none.
    public func live(of shape: ShapeID) -> LiveReading? { evaluation.entry(shape).flatMap { $0.kind.live?.reading(of: $0.record) } }

    // MARK: Answering what it stopped for

    /// Asks the main actor what the calls that threw `needsMain` noted, all at once, in this turn.
    @MainActor
    public func answerNow() {
        do throws(QueryError) {
            try evaluation.answerAskedNow()
        } catch {
            if error.reason == .boardClosed { closed = error }
        }
    }

    /// Asks the main actor what the calls that threw `needsMain` noted, in slices of `QueryBudget.slice` each, so what the main
    /// actor does between them runs between them. Throws `board_closed` once the file is gone, and `cancelled` when the task is.
    public func answer() async throws(QueryError) {
        // Time is counted on whichever thread this runs on, which may not be the one the reader was made on.
        evaluation.resume()
        do throws(QueryError) {
            try await evaluation.answerAsked()
        } catch {
            if error.reason == .boardClosed { closed = error }
            throw error
        }
    }
}

extension QueryError {
    /// The same, a shape it names by the id it was read by said by the title that was written for it.
    fileprivate func saying(_ names: [String: ShapeID]) -> QueryError {
        var said = self
        if case .shape(let id)? = subject, let title = names.filter({ $0.value.rawValue == id }).keys.min() {
            said.message = message.replacingOccurrences(of: "#\(id.uuidString)", with: title)
        }
        said.errors = errors.map { $0.saying(names) }
        return said
    }
}
