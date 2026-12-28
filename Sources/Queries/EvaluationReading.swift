import Canvas
import FuzzyMatching
import QueryLanguage
import Topology

// What a reader's answers go by (`QueryReader`): the evaluation as `admitted` runs it, one text asked of one shape at a time,
// that says what each answer read. Every shape whose record was tested, whose edges were listed, whose place (what it holds,
// what it is inside) was listed, that stood between two on a walk, or that is at an end of an edge read from what carries it, is
// met; whatever lists every shape (a walk of the kinds, an attribute asked of them all, what is not something) makes the answer
// wide, which says no shape. What a node that was matched among every shape went by is kept with its answer, and added to what
// each answer that uses it went by.

/// The shapes an answer went by, as it is worked out: a shape is noted where something is read of it, as often as it is read,
/// and the notes are made into the shapes met, each once, when the answer is done, or sooner when they pass a few times
/// `QueryBudget.met`. More shapes than that and the answer is wide, and none is kept.
final class Reading {
    private var notes: [ShapeID] = []
    /// Those of them whose edges were read, or that are at an end of one read from what carries it.
    private var edged: [ShapeID] = []
    private(set) var isWide = false
    /// The shapes passed over because their live values weren't known, with why: kept for a wide answer too.
    private(set) var missing: MissingValues = [:]

    func noteMissing(_ id: ShapeID, _ why: String) { missing[id] = why }

    func note(_ id: ShapeID) {
        guard !isWide else { return }
        notes.append(id)
        if notes.count > 4 * QueryBudget.met { compact() }
    }

    func noteEdges(of id: ShapeID) {
        guard !isWide else { return }
        edged.append(id)
        note(id)
    }

    func noteEveryShape() {
        isWide = true
        notes = []
        edged = []
    }

    func absorb(_ other: Reading) {
        if !other.missing.isEmpty { missing.merge(other.missing) { first, _ in first } }
        guard !isWide else { return }
        if other.isWide {
            noteEveryShape()
        } else {
            notes += other.notes
            edged += other.edged
            if notes.count > 4 * QueryBudget.met { compact() }
        }
    }

    /// What the answer went by: the shapes met, and those of them met for their edges, each once and in no order, and whether it
    /// is wide, when none are kept.
    func conclusion() -> (met: [ShapeID], edged: [ShapeID], isWide: Bool) {
        compact()
        return (notes, edged, isWide)
    }

    /// Keeps each shape noted once.
    func compact() {
        guard !isWide else { return }
        let unique = Set(notes)
        guard unique.count <= QueryBudget.met else { return noteEveryShape() }
        notes = Array(unique)
        edged = Array(Set(edged))
    }
}

extension Evaluation {
    /// What one text asked of one shape matches, in file order, and what that went by.
    struct Terms {
        let ids: [ShapeID]
        let met: [ShapeID]
        let edged: [ShapeID]
        let isWide: Bool
        /// The shapes whose live values it went by and nobody has said, with why.
        let missing: MissingValues
        /// What each anchor of the plan that was worked out matched among every shape, for `recheck`.
        let anchors: [PlanNodeID: Set<ShapeID>]
    }

    /// What `plan` matches for the shape `bound` (nil for a plan that uses no word bound to one), in file order, and the shapes
    /// the answer went by. Refuses as `admitted` does a text with a title or an id no shape has, a scope no shape has, and a
    /// plan whose scope is unbound; stops for the main actor where it needs a derived name, a verdict, or a word prepared.
    /// What a node that mentions no word bound per request matched is kept for the next ask of the same text.
    func terms(of plan: QueryPlan, anchors places: [StandingAnchor], scope bound: ShapeID?) throws(EvaluationStop) -> Terms {
        try checkCancelled()
        if let refusal = plan.unbound(by: bound == nil ? nil : .scope) { throw .refused(refusal) }
        try prepared(for: plan)
        try checkNames(of: plan)
        scope = bound.map { PartAddress($0) }
        try checkScope(of: plan)
        let key = SharedPlan(text: plan.text, view: snapshot.topology.view)
        sharing = shared.removeValue(forKey: key) ?? [:]
        sharingSettings = sharedSettings.removeValue(forKey: key) ?? [:]
        defer {
            shared[key] = sharing
            sharedSettings[key] = sharingSettings
            sharing = nil
            sharingSettings = nil
            reading = nil
        }
        sets.removeAll(keepingCapacity: true)
        settings.removeAll(keepingCapacity: true)
        let went = Reading()
        // What the text is answered for, whatever the answer reads of it: with one of these gone, or no longer what it was, the
        // text may be refused.
        for witness in witnesses[plan.text] ?? [] { went.note(witness) }
        if let bound, !plan.uses.scope.isEmpty { went.note(bound) }
        reading = went
        let found = try matches(plan.root, among: .all)
        reading = nil
        let ids = try inFileOrder(found)
        var kept: [PlanNodeID: Set<ShapeID>] = [:]
        for anchor in places {
            if let set = !anchor.mentionsScope && sharing != nil ? sharing?[anchor.id] : sets[anchor.id] { kept[anchor.id] = set }
        }
        let (met, edged, isWide) = went.conclusion()
        return Terms(ids: ids, met: met, edged: edged, isWide: isWide, missing: went.missing, anchors: kept)
    }

    /// Which of `shapes` match `plan` now, for the shape `bound`, asked of each alone, if every anchor of the plan matches
    /// among them what it matched among every shape (`anchors`, as `terms` kept them): nil when one does not, or was not worked
    /// out, since then what the others match may have moved too; and nil when another shape, of a kind a word of the plan judges
    /// (`judged`), carries an edge to or from one of them, since a word may read the records at the ends of the edges a shape carries;
    /// and nil when the live values of one of them aren't known, which only a whole answer says.
    func recheck(_ shapes: Set<ShapeID>, of plan: QueryPlan, anchors places: [StandingAnchor], judged: JudgedKinds, scope bound: ShapeID?,
                 since kept: [PlanNodeID: Set<ShapeID>]) throws(EvaluationStop) -> Set<ShapeID>? {
        try checkCancelled()
        if let refusal = plan.unbound(by: bound == nil ? nil : .scope) { throw .refused(refusal) }
        try prepared(for: plan)
        if !judged.isEmpty, shapes.contains(where: { isJudgedFromAfar($0, judged, beside: shapes) }) { return nil }
        scope = bound.map { PartAddress($0) }
        reading = nil
        sets.removeAll(keepingCapacity: true)
        sets.merge(kept) { first, _ in first }
        passedOver = [:]
        // One that has gone matches nothing, and leaves the anchors it was among not as they were.
        let there = shapes.filter { entry($0) != nil }
        for anchor in places {
            try checkCancelled()
            guard let before = kept[anchor.id], try matches(anchor, among: .only(there)) == before.intersection(shapes) else { return nil }
        }
        let found = try matches(plan.root, among: .only(there))
        return passedOver.isEmpty ? found : nil
    }

    /// Refuses the titles and ids in the plan as `answer` does, whatever shape it is asked of, and answers nothing else: each
    /// text, once.
    func checkNames(of plan: QueryPlan) throws(EvaluationStop) {
        guard !namesChecked.contains(plan.text) else { return }
        scope = nil
        reading = nil
        try checkNames(in: plan)
        witnesses[plan.text] = try witnesses(of: plan)
        namesChecked.insert(plan.text)
    }

    /// Whether a shape of the `judged` kinds, none of `shapes`, carries an edge to or from `shape`.
    private func isJudgedFromAfar(_ shape: ShapeID, _ judged: JudgedKinds, beside shapes: Set<ShapeID>) -> Bool {
        func carried(in topology: TopologySnapshot) -> Bool {
            topology.hasEdges(of: shape, .either, types: .all) { edge in
                !shapes.contains(edge.carrier) && (topology.shape(edge.carrier).map { judged.contains($0.kind) } ?? false)
            }
        }
        return carried(in: snapshot.topology) || (judged.isAsDrawn && carried(in: snapshot.topology.reading(.literal)))
    }

    /// Notes the words of `plan` that take a text and have not been prepared, and stops for the main actor to prepare them.
    private func prepared(for plan: QueryPlan) throws(EvaluationStop) {
        var missing: Set<String> = []
        for key in plan.uses.pseudoClasses where !isPrepared(key) { missing.insert(key) }
        guard !missing.isEmpty else { return }
        unprepared.formUnion(missing)
        throw .needsMain
    }

    /// Whether the word a plan keeps under `key` has a value, or has none to prepare (a relation over edges).
    func isPrepared(_ key: String) -> Bool {
        if snapshot.words[key] != nil { return true }
        switch vocabulary.declaration(forKey: key)?.meaning {
        case .pseudoClass?, .fileRelation?: return false
        case .relation?, nil: return true
        }
    }

    /// A shape's name as queries call it; stops for the main actor for a derived one not asked yet.
    func name(of id: ShapeID) throws(EvaluationStop) -> String? {
        try checkCancelled()
        reading = nil
        try readNames([id])
        return name(id)
    }

    /// The shapes each of `titles` names, in file order, for those that name any.
    func shapes(named titles: Set<String>) throws(EvaluationStop) -> [String: [ShapeID]] {
        reading = nil
        let index = try titleIndex()
        var found: [String: [ShapeID]] = [:]
        for title in titles { found[title] = index.shapes(named: title) }
        return found
    }

    func names(like title: String, limit: Int) throws(EvaluationStop) -> [String] {
        reading = nil
        return Suggestions.closest(to: title, among: try titleIndex().names, limit: limit)
    }

    /// The names of `ids`, those missing asked of the main actor together.
    func names(of ids: [ShapeID]) throws(EvaluationStop) -> [String?] {
        try checkCancelled()
        reading = nil
        try readNames(ids)
        return ids.map { name($0) }
    }
}
