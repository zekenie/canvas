import Canvas
import Topology

// What a standing query reads of a plan: where it stands on other shapes (its anchors), and what
// beyond a shape's own record a commit may change under it (edges, containment, whether a shape is
// there at all, the names of the shapes its values name). A shape's answer is a function of its own
// record, of where it is in the containment tree, of its edges, of those names, of the facts the
// words take, and of what the plan's anchors match among every shape; so an answer kept for a shape
// no commit names holds while those hold.

/// Where a plan stands on what other shapes match: a list or a node evaluated among every shape
/// whatever the candidates of the node that holds it (what `:inside(S)`, `S T`, `S > T`, `:has(S)`,
/// an edge word's and a relation's S match). What it matched is kept with a standing query's
/// answer, and a commit's shapes are checked against it before they're answered with it.
struct StandingAnchor: Sendable {
    enum Shapes: Sendable {
        case list(PlanList)
        case node(PlanNode)
    }

    let shapes: Shapes
    /// Whether it is inside an `:as-drawn()`: worked out by itself, its edges are read as they were drawn too.
    var isAsDrawn = false

    var id: PlanNodeID {
        switch shapes {
        case .list(let list): list.id
        case .node(let node): node.id
        }
    }

    var mentionsScope: Bool {
        switch shapes {
        case .list(let list): list.mentionsScope
        case .node(let node): node.mentionsScope
        }
    }

    /// Whether it, asked among every shape, starts from a walk of them all.
    var walksEveryShape: Bool {
        switch shapes {
        case .list(let list): list.walksEveryShape
        case .node(let node): node.walksEveryShape
        }
    }
}

/// What a plan reads of a file beyond the shape it is asked about, worked out once from the plan alone: what a standing
/// query keeps its answer current by, and what a reader's answers are kept by. A change reaches a plan's answer for a
/// shape only by what it names here, or by a shape the answer went by (`QueryTerms.met`): a shape's own record, its
/// place in the containment tree, its edges, what the words' facts say, and what the plan's anchors match among every
/// shape.
public struct QueryPlanReads: Sendable, Equatable {
    /// The edge types it reads, each with those under it: nil for none, `everyType` for any.
    public internal(set) var edgeTypes: Set<EdgeTypeID>?
    /// Whether it reads edges of every type (an edge word with no types, a word of a plugin's, which
    /// is handed the shape's edges).
    public internal(set) var everyType = false
    /// Containment: `:inside`, a space, `>`, `:has`, `:top-level`, and a plugin's word, which is
    /// handed the shape's place.
    public internal(set) var containment = false
    /// Whether a shape's answer reads what's inside it: `:has`. A shape that holds nothing changing
    /// place changes the answers of the shapes it was inside and is inside now, which are asked with
    /// it. (A plugin's word is taken to judge a shape by its own place, as `containment` says.)
    public internal(set) var descendants = false
    /// Whether a shape being there at all is read of shapes other than it: `:dangling`, whose far
    /// ends may go without the carrier changing.
    public internal(set) var presence = false
    /// Whether where a shape is may be read: a plugin's word, which is handed the record, box and
    /// all. A shape that only moved is asked again for such a plan.
    public internal(set) var box = false
    /// Whether a shape's own record, beyond its kind and the container it is in, is read: an
    /// attribute, `:contains`, a plugin's word, a relation of the file (a fact says what others say of a
    /// shape, and may be silent of what only that shape does: a note that lists a type moves none of the types').
    public internal(set) var records = false
    /// Whether the name of a shape it tests is read (`[title=…]`, `:contains`): a derived name moves
    /// with what its plugin works it out of, which the shape's own record doesn't show.
    public internal(set) var names = false
    /// Whether the name of a shape the values of one it tests name is read: a test inside an attribute that reads as that shape's
    /// name now (`PathTest.namedBy`: an endpoint's body, the type note's title). A rename changes the answers of shapes the commit doesn't
    /// name.
    public internal(set) var namesInValues = false
    /// The names, folded, it looks shapes up by (`"Acme"`, `:edge-to("Acme")`): what a title goes by is the
    /// names of every shape, so an answer that reads one is changed by a shape named so coming or going, or
    /// another's name moving to or from it, which no shape the answer met says. A plan that names none of
    /// them is not told by a rename.
    public internal(set) var titles: Set<String> = []
    /// The shapes it names by id (`#id`): a shape with one of these ids being added or removed changes
    /// the answer, or whether there is one.
    public internal(set) var ids: Set<ShapeID> = []
    /// The words, as the plan keys them (a word with a text is one for each text), and the media types of
    /// the text formats, whose prepared values it reads. What each prepared value is made of, the facts of
    /// the file (`QueryFileFact`), moves with a revision that a reader says (`QueryReader.factMarks(of:)`):
    /// a type built on another, which `:is-a` follows, is a fact and no shape a plan met.
    public internal(set) var facts: Set<String> = []
    /// Whether some part of it starts from nothing but a walk of every shape (a kind or an attribute with
    /// no id, title, scope word, edge word, containment word or word of a plugin's beside it, whose
    /// seeds a plugin may give), whatever shape it is asked about: its answers are wide, unless the rest of
    /// a compound leaves that part nothing to say. A plan that says no may still read many, as an edge word does of a shape with many edges.
    public internal(set) var everyShape = false

    public init() {}

    /// Whether a change to the edges of these types (by type, with what each touched) reaches it.
    public func reads(_ touchedByType: [EdgeTypeID: Set<ShapeID>]) -> Bool {
        if everyType { return !touchedByType.isEmpty }
        guard let edgeTypes else { return false }
        return touchedByType.keys.contains(where: edgeTypes.contains)
    }

    /// Whether it reads edges of this type.
    public func reads(_ type: EdgeTypeID) -> Bool {
        everyType || edgeTypes?.contains(type) == true
    }
}

extension QueryPlan {
    /// Its anchors, each after those inside it, so a check of one reads those inside it as checked.
    var standingAnchors: [StandingAnchor] {
        var found: [StandingAnchor] = []
        root.collectAnchors(into: &found)
        return found
    }

    /// What it reads beyond the shape it is asked about.
    public var reads: QueryPlanReads {
        var reads = QueryPlanReads()
        func note(_ types: PlanEdgeTypes) {
            guard let types = types.types else { return reads.everyType = true }
            reads.edgeTypes = (reads.edgeTypes ?? []).union(types)
        }
        root.forEachNode { node in
            switch node.op {
            case .edges(_, _, _, let types, _), .relation(_, _, let types, _):
                note(types)
            case .dangling(let types):
                note(types)
                reads.presence = true
            case .scope(let word) where word.readsEdges:
                reads.everyType = true
            case .has:
                reads.containment = true
                reads.descendants = true
            case .inside, .parentIn, .ancestorIn, .topLevel:
                reads.containment = true
            case .pseudo, .textPseudo:
                reads.everyType = true
                reads.containment = true
                reads.box = true
                reads.records = true
            case .fileRelation:
                reads.records = true
            case .title(let folded, _):
                reads.titles.insert(folded)
            case .id(let id):
                reads.ids.insert(id)
            case .attribute(_, let readers):
                for reader in readers {
                    switch reader.source {
                    case .property: reads.records = true
                    case .names: reads.names = true
                    }
                    if case .path(let path) = reader.test.comparison, path.namedBy != nil { reads.namesInValues = true }
                }
            case .contains:
                reads.records = true
                reads.names = true
            default:
                break
            }
        }
        reads.facts = uses.pseudoClasses.union(uses.textFormats)
        reads.everyShape = root.walksEveryShape || standingAnchors.contains(where: \.walksEveryShape)
        return reads
    }
}

/// The kinds of the shapes a plan's words of a plugin's judge, as far as the plan says: a word beside a kind judges shapes of
/// that kind alone.
struct JudgedKinds: Sendable {
    /// Nil for any kind.
    private(set) var kinds: Set<ShapeKind>? = []
    /// Whether a word inside an `:as-drawn()` judges some: by the edges they carry as those were drawn.
    private(set) var isAsDrawn = false

    mutating func add(_ more: Set<ShapeKind>?) {
        guard let known = kinds, let more else { return kinds = nil }
        kinds = known.union(more)
    }

    /// Adds what the words inside an `:as-drawn()` judge.
    mutating func add(asDrawn inner: JudgedKinds) {
        add(inner.kinds)
        if !inner.isEmpty { isAsDrawn = true }
    }

    func contains(_ kind: ShapeKind) -> Bool { kinds?.contains(kind) ?? true }
    var isEmpty: Bool { kinds?.isEmpty == true }
}

extension QueryPlan {
    /// The kinds its words of a plugin's judge, in its anchors too.
    var judgedKinds: JudgedKinds {
        var judged = JudgedKinds()
        for item in root.items { item.collectJudged(within: nil, into: &judged) }
        return judged
    }
}

extension PlanNode {
    /// Adds the kinds its words judge, where the nodes beside it leave shapes of `kinds` alone (nil: any).
    fileprivate func collectJudged(within kinds: Set<ShapeKind>?, into judged: inout JudgedKinds) {
        func visit(_ list: PlanList, _ kinds: Set<ShapeKind>?) {
            for item in list.items { item.collectJudged(within: kinds, into: &judged) }
        }
        switch op {
        case .pseudo, .textPseudo:
            judged.add(kinds)
        case .and(let nodes):
            var own = kinds
            for case .kinds(let wanted) in nodes.lazy.map(\.op) { own = own.map(wanted.intersection) ?? wanted }
            for node in nodes { node.collectJudged(within: own, into: &judged) }
        case .not(let list), .is(let list):
            visit(list, kinds)
        case .asDrawn(let list):
            var inner = JudgedKinds()
            for item in list.items { item.collectJudged(within: kinds, into: &inner) }
            judged.add(asDrawn: inner)
        case .inside(let list), .parentIn(let list), .ancestorIn(let list), .relation(_, let list, _, _), .fileRelation(_, let list):
            visit(list, nil)
        case .has(let items):
            for item in items { item.node.collectJudged(within: nil, into: &judged) }
        case .edges(_, let first, let second, _, _):
            visit(first, nil)
            if let second { visit(second, nil) }
        case .all, .kinds, .title, .id, .attribute, .contains, .topLevel, .currentBoard, .scope, .dangling:
            break
        }
    }
}

extension PlanList {
    /// Whether it, asked among every shape, starts from a walk of them all.
    fileprivate var walksEveryShape: Bool { items.contains { $0.walksEveryShape } }
}

extension PlanNode {
    /// Whether it, asked among every shape, starts from a walk of them all: a kind, an attribute, text, what is not
    /// something, the top level, every shape; a compound unless one of its nodes finds shapes by something else (an id,
    /// a title, a word bound per request, an edge or containment word, a word of a plugin's: its seeds are its own).
    fileprivate var walksEveryShape: Bool {
        switch op {
        case .all, .kinds, .attribute, .contains, .not, .topLevel, .currentBoard: true
        case .id, .title, .scope, .edges, .relation, .fileRelation, .inside, .parentIn, .ancestorIn, .has, .dangling, .pseudo, .textPseudo: false
        case .is(let list), .asDrawn(let list): list.walksEveryShape
        case .and(let nodes): nodes.allSatisfy(\.walksEveryShape)
        }
    }
}

extension PlanList {
    fileprivate func collectAnchors(into found: inout [StandingAnchor]) {
        for item in items { item.collectAnchors(into: &found) }
    }
}

extension PlanNode {
    fileprivate func collectAnchors(into found: inout [StandingAnchor]) {
        func anchor(_ list: PlanList) {
            list.collectAnchors(into: &found)
            found.append(StandingAnchor(shapes: .list(list)))
        }
        switch op {
        case .not(let list), .is(let list):
            list.collectAnchors(into: &found)
        case .asDrawn(let list):
            let first = found.count
            list.collectAnchors(into: &found)
            for index in first..<found.count { found[index].isAsDrawn = true }
        case .inside(let list), .parentIn(let list), .ancestorIn(let list):
            anchor(list)
        case .has(let items):
            for item in items {
                item.node.collectAnchors(into: &found)
                found.append(StandingAnchor(shapes: .node(item.node)))
            }
        case .edges(_, let first, let second, _, _):
            anchor(first)
            if let second { anchor(second) }
        case .relation(_, let list, _, _), .fileRelation(_, let list):
            anchor(list)
        case .and(let nodes):
            for node in nodes { node.collectAnchors(into: &found) }
        case .all, .kinds, .title, .id, .attribute, .contains, .topLevel, .currentBoard, .scope, .dangling, .pseudo, .textPseudo:
            break
        }
    }
}

/// What a standing query asks an evaluation: the whole file (`shapes` nil), or a commit's shapes,
/// each answered with what the anchors matched as of the last whole answer (`anchors`), once the
/// shapes `checked` (those and the shapes of the asks still out) are found to leave each anchor as
/// it was.
struct StandingAsk: Sendable {
    let plan: QueryPlan
    let anchorPlaces: [StandingAnchor]
    let shapes: Set<ShapeID>?
    let checked: Set<ShapeID>
    let anchors: [PlanNodeID: Set<ShapeID>]
}

/// What an evaluation answers a standing query: every match, and what each anchor matched (asked
/// for the whole file, or for a commit's shapes that moved an anchor, `escalated`); or which of the
/// shapes asked match.
enum StandingAnswer: Sendable {
    case whole(matches: Set<ShapeID>, anchors: [PlanNodeID: Set<ShapeID>], escalated: Bool)
    case shapes(matching: Set<ShapeID>)
}
