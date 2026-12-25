import Canvas
import CanvasRPC
import CoreGraphics
import DrawScript
import FuzzyMatching
import Geometry
import Topology

// Edges through stand-ins. An arrow can't leave its board, and a shape many arrows point at needs no
// arrow from each: a stand-in (Topology's, `registry.standIns`: a pill that stands for a shape, so an
// arrow into it is an arrow into the shape) is put beside what the edge starts from, on the board the
// run draws on, standing for the end that's on another board, or far off on this one. `draw` knows no kind
// of stand-in: it asks what stands in, and for which shapes, as Topology says (`StandIns`), and the kind makes its own.
//
// An edge goes through a stand-in when its statement says so (`via: <kind>`, the kind to put beside
// the start, standing for the end) or when `goesThroughStandIn` says so: for the end that's off the
// board the run draws on, and on one board for the end of an edge that is far, runs over a shape or is one
// of a crowd from one shape's rows. The stand-in is a new shape of the run, placed as any new shape is (where
// the edge's own placements and `in` say, as a shape statement's would place it; else beside the shape
// on the board, right of it when that's the start, left of it when it's the end, or on the side the
// edge names for it), drawn before the arrow. An arrow already on the board between the
// near end and a stand-in whose record stands for exactly the far end is that edge, so a run again
// draws neither a second arrow nor a second stand-in, and `delete edge` takes the arrow, and the
// stand-in if that leaves it with none, as `delete "X"` takes one X's arrows leave with none. It's
// found on whichever board it is: the run draws there (`DrawBoard.swift`), by the same `edgeMatches`.

/// A shape an edge names that's on a board other than the one the run draws on.
struct FarShape {
    let record: AnyShapeRecord
    let board: BoardID
}

/// What an edge's end names: a shape on the board the run draws on (one the board has, or the item
/// of one the script draws), or one elsewhere in the file.
enum EdgeEndFound {
    case here(ShapeID, item: Int?)
    case away(FarShape)

    var id: ShapeID {
        switch self {
        case .here(let id, _): id
        case .away(let far): far.record.id
        }
    }
}

/// The stand-in a run makes for an edge: its shape (an item of the run), which end of the edge it
/// stands for, and its kind.
struct NewStandIn {
    let id: ShapeID
    let place: EdgePlace
    let kind: ShapeKind
    /// The edge reuses a stand-in that was there, or an earlier edge of the run made (`share:`), and
    /// the title of the shape it is beside, when the edge named it (`share: "A"`).
    var shared = false
    var sharedWith: String?
}

/// A stand-in the run made for an edge, for `share:` to find: the shape it stands for, the container
/// it goes in (the one its edge names, `in "F"`, else the one the edge's other end was in when it was
/// made), and its kind.
struct MadeStandIn {
    let id: ShapeID
    let stoodFor: ShapeID
    let container: ShapeID?
    let kind: ShapeKind
    /// The row it stands for (a row that stands alone: an endpoint); nil for a pill for a shape.
    var row: PartID? = nil
}

/// An end of an edge, as the decision whether the edge goes through a stand-in reads it.
struct EdgeEnd {
    let record: AnyShapeRecord
    let board: BoardID
    /// Where it is, once the run's shapes are placed; nil before.
    var rect: CGRect?
}

/// A connection on the board that is an edge as written: how the arrow reaches the ends.
struct EdgeMatch {
    let connection: BoardConnection
    /// The end of the edge the arrow reaches through a stand-in, and that stand-in: nil for an arrow
    /// drawn straight between the ends.
    let standIn: (place: EdgePlace, id: ShapeID, kind: ShapeKind)?
    /// Whether the arrow runs the other way round from the edge as written: `<->` finds one drawn so.
    let reversed: Bool
}

/// What tells the edges of one pair apart in a statement that writes some of it: the values it gives
/// the edge kind's identity keys (`DrawEdgeIdentities`), by key, as the value writers left them (an
/// `is:` title as the id it became). Equal by meaning: a list of ids is a set, and an absent key, `null`
/// and an empty list are one "none".
struct EdgeIdentity {
    /// Every identity key of the edge kind, written or not.
    let keys: [String]
    let written: [String: JSONValue]

    /// nil when the statement writes none of the keys: it addresses the pair.
    init?(keys: [String], settings: JSONObject) {
        let written = settings.filter { keys.contains($0.key) }
        guard !written.isEmpty else { return nil }
        self.keys = keys
        self.written = written
    }

    /// What a value says, as a set: none is empty.
    static func meaning(_ value: JSONValue?) -> Set<JSONValue> {
        switch value {
        case nil, .null?: []
        case .array(let items)?: Set(items)
        case let value?: [value]
        }
    }

    /// Whether the arrow holds what the statement writes, for each key it writes.
    func matches(_ record: AnyShapeRecord) -> Bool {
        let held = record.propertiesJSON      // made at each reading: once an arrow, not once a key
        return written.allSatisfy { Self.meaning($0.value) == Self.meaning(held?[$0.key]) }
    }

    /// Whether the statement writes none: `is: null`, which addresses the plain arrow.
    var isNone: Bool { written.values.allSatisfy { Self.meaning($0).isEmpty } }

    /// Whether the arrow holds none of the kind's identity keys: a plain arrow.
    func isPlain(_ record: AnyShapeRecord) -> Bool {
        let held = record.propertiesJSON
        return keys.allSatisfy { Self.meaning(held?[$0]).isEmpty }
    }

    /// Whether another statement writes a different value for a key both write.
    func differs(from other: EdgeIdentity) -> Bool {
        written.contains { key, value in other.written[key].map { Self.meaning($0) != Self.meaning(value) } ?? false }
    }
}

/// What an edge statement writes of the maker's attributes that tell two arrows of a pair apart (a channel: `DrawEdging.tellsApart`),
/// as written: which of the pair's arrows it is about, beside its identity. nil when it writes none, or the word that says it tells
/// none (`channel: none`), which is no other arrow than the pair's own; a `delete edge` that writes that word (`takesNone`) is
/// about the arrows that hold none.
struct EdgeApart {
    /// By key, what it writes; nil for the word that says none.
    let written: [String: String?]

    init?(tellsApart: [String: String], attributes: [String: String], takesNone: Bool = false) {
        var written: [String: String?] = [:]
        for (key, value) in attributes {
            guard let none = tellsApart[key], value != none || takesNone else { continue }
            written.updateValue(value == none ? nil : value, forKey: key)
        }
        guard !written.isEmpty else { return nil }
        self.written = written
    }

    /// Whether the arrow holds what the statement writes, for each key it writes.
    func matches(_ record: AnyShapeRecord) -> Bool {
        let held = record.propertiesJSON
        return written.allSatisfy { key, value in value.map { held?[key] == .string($0) } ?? (held?[key] == nil || held?[key] == .null) }
    }

    /// Whether the arrow holds none of the keys the statement writes: a plain arrow.
    func isPlain(_ record: AnyShapeRecord) -> Bool {
        let held = record.propertiesJSON
        return written.keys.allSatisfy { held?[$0] == nil || held?[$0] == .null }
    }

    /// Whether another statement writes a different value for a key both write.
    func differs(from other: EdgeApart) -> Bool {
        written.contains { key, value in other.written[key].map { $0 != value } ?? false }
    }
}

extension Drawing {
    // MARK: The decision

    /// Whether an edge goes through a stand-in when its statement doesn't say (`via:`): the one place
    /// that decides, and the place to grow. An edge whose ends are on different boards does,
    /// since an arrow can't leave its board: it's drawn into (or out of) a stand-in for the end that's
    /// off the board the run draws on, beside the end that's on it. So does one whose ends stand too far
    /// apart on one board, or less far where the line between them runs over another shape (`runsOver`, asked only then),
    /// into a stand-in for its end: asked again once they are placed (`routeUnconnectable`). And so does one of several from rows of
    /// one shape to another as a whole, however near (`arrows`, how many: `rowArrows`).
    /// Whatever else makes two shapes not really connectable is for this function to say, and nothing else decides.
    static func goesThroughStandIn(from: EdgeEnd, to: EdgeEnd, arrows: Int = 1, runsOver: () -> Bool = { false }) -> Bool {
        if from.board != to.board || arrows >= PlacingStyle.crowded { return true }
        guard let from = from.rect, let to = to.rect else { return false }
        let gap = gap(from, to)
        return gap > PlacingStyle.connectable || gap > PlacingStyle.connectableOverShapes && runsOver()
    }

    /// How far apart two boxes stand: 0 where they meet.
    static func gap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        hypot(max(a.minX - b.maxX, b.minX - a.maxX, 0), max(a.minY - b.maxY, b.minY - a.maxY, 0))
    }

    /// Sends the run's edges on one board whose statements don't say (`via:`, or how the line runs, as `bend:` does) through
    /// stand-ins, where their ends came out not really connectable. Once its shapes are placed, so none of them moves for a
    /// stand-in; a program's run says itself what goes through what. What nothing can stand for is drawn straight, and so is an edge no stand-in takes as it's written.
    ///
    /// Answers the edges sent only because their lines run over a shape: those go back to the line where the stand-in lands no
    /// better (`landPills(clearing:)`).
    mutating func routeUnconnectable() throws(DrawError) -> [Int] {
        let shapedBy = edging?.line?.shapedBy(registry) ?? []
        func saysNothing(_ edge: EdgeItem) -> Bool { edge.standIn == nil && edge.edge.via == nil && !shapedBy.contains { edge.settings[$0] != nil } }
        guard !measuring, !options.program, edges.contains(where: saysNothing), let standIns, !standIns.makers.isEmpty else { return [] }
        let places = Dictionary(items.enumerated().map { ($1.record.id, $0) }, uniquingKeysWith: { first, _ in first })
        let carried = carriedShapes()
        /// An end where the run leaves it: nil for one elsewhere, one a frame the run moves takes along, and a stand-in.
        func end(_ id: ShapeID) -> EdgeEnd? {
            guard carried[id] == nil, let record = places[id].map({ items[$0].record }) ?? target.document[id], !standIns.kinds.contains(record.kind),
                  let rect = box(of: id), rect.isFinite, !rect.isNull else { return nil }
            return EdgeEnd(record: record, board: target.board, rect: rect)
        }
        var routed: [Int] = [], crossed: [Int] = [], gathered: Set<EdgeEnds> = []
        // The board with every edge straight, worked out for the first edge long enough to ask.
        var straight: (lines: LinesOverShapes, arrows: [Int: AnyShapeRecord])??
        let rowArrows = rowArrows(saysNothing)
        for index in edges.indices {
            let edge = edges[index]
            guard saysNothing(edge), let from = end(edge.from), let to = end(edge.to) else { continue }
            var runsOver = false
            let isFar = Self.goesThroughStandIn(from: from, to: to, runsOver: {
                if straight == nil { straight = .some(linesAsLeft()) }
                guard let straight = straight ?? nil, let arrow = straight.arrows[index], target.document[arrow.id] == nil else { return false }
                runsOver = !straight.lines.over(arrow).isEmpty
                return runsOver
            })
            let pair = EdgeEnds(from: edge.from, to: edge.to), isCrowded = !isFar && edge.fromPart != nil && edge.toPart == nil
            guard isFar || isCrowded && Self.goesThroughStandIn(from: from, to: to, arrows: rowArrows[pair]?.count ?? 1),
                  let standIn = try routeEdge(edge.edge, edge.statement, written: "\(Keyword.edge.rawValue) \(edge.edge.written)",
                                              from: .here(edge.from, item: places[edge.from]), to: .here(edge.to, item: places[edge.to]),
                                              fromName: edge.fromName, toName: edge.toName, via: nil, identity: edge.identity, apart: edge.apart,
                                              parts: (edge.fromPart, edge.toPart), far: true) else { continue }
            edges[index].standIn = standIn
            edges[index].isCrowded = isCrowded
            edgesThrough[standIn.id, default: []].append(index)
            routed.append(index)
            if runsOver { crossed.append(index) }
            if isCrowded, !gathered.contains(pair) {
                gathered.insert(pair)
                routed += gather(rowArrows[pair]?.lines ?? [], with: edges[index])
            }
        }
        guard !routed.isEmpty else { return [] }
        _ = provisionalConnections()
        let refused = routed.filter { edges[$0].provisional == nil }
        guard !refused.isEmpty else { return crossed }
        for index in refused { straighten(index) }
        _ = provisionalConnections()
        return crossed.filter { !refused.contains($0) }
    }

    /// Lands the stand-ins (`landPills()`), those of `crossed`, the edges sent through one because their lines run over a shape, only
    /// where that is better: on nothing and under no line, their own lines over nothing. An edge whose stand-in isn't goes back to its line, which is
    /// warned of, and what is left is landed again.
    mutating func landPills(clearing crossed: [Int]) {
        let said = notes
        landPills()
        straightenCrowded(said)
        var crossed = crossed
        while !crossed.isEmpty, let (lines, arrows) = linesAsLeft() {
            let pills = Set(crossed.compactMap { edges[$0].standIn?.id })
            let under = lines.under(pills)
            let worse = crossed.filter { index in
                guard let pill = edges[index].standIn?.id, let arrow = arrows[index] else { return true }
                return under.contains(pill) || !lines.over(arrow).isEmpty || !lines.isClear(pill)
            }
            guard !worse.isEmpty else { return }
            crossed.removeAll(where: worse.contains)
            landAgain(straightening: worse, said)
        }
    }

    /// Lands what is left again, once the edges at `indices` are drawn straight; `said` are the notes there were before any landed.
    private mutating func landAgain(straightening indices: [Int], _ said: [DrawWarning]) {
        for index in indices { straighten(index) }
        _ = provisionalConnections()
        for index in items.indices where items[index].landsWhereFree && items[index].joined != nil {
            (items[index].placed, items[index].zones, items[index].landsWhereFree) = (nil, [], false)
        }
        notes = said
        showCards()
        landPills()
    }

    /// Draws the edges straight that there is no card for: near as their shapes are, a name beside the shape itself is no clearer.
    private mutating func straightenCrowded(_ said: [DrawWarning]) {
        while true {
            let without = edges.indices.filter { index in
                guard edges[index].isCrowded, let id = edges[index].standIn?.id, let item = items.first(where: { $0.record.id == id }) else { return false }
                return item.existing == nil && standIns?.card(item.record) == nil
            }
            guard !without.isEmpty else { return }
            landAgain(straightening: without, said)
        }
    }

    /// The lines over the board as the run, as far as it is placed, leaves it, and the arrow of each of its edges there: nil where
    /// the run draws no arrows, or its arrows have no lines to ask.
    private func linesAsLeft() -> (lines: LinesOverShapes, arrows: [Int: AnyShapeRecord])? {
        // Made on a copy: what an edge keeps of its arrow is what it is drawn as.
        var copy = self
        _ = copy.provisionalConnections()
        let arrows = Dictionary(uniqueKeysWithValues: copy.edges.enumerated().compactMap { index, edge in edge.provisional.map { (index, $0) } })
        var changed = items.map { item in
            var record = item.record
            record.box = boxWritten(of: item) ?? record.box
            return record
        }
        for (id, container) in carriedShapes() {
            guard var record = target.document[id], let from = container.box?.origin, let box = record.box,
                  let to = items.first(where: { $0.record.id == container.id }).flatMap({ boxWritten(of: $0) })?.origin else { continue }
            record.box = box.offsetBy(dx: to.x - from.x, dy: to.y - from.y)
            changed.append(record)
        }
        changed += arrows.values
        let byID = Dictionary(changed.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let there = target.document.shapes.filter { !deleted.contains($0.id) }
        let known = Set(there.map(\.id))
        let document = CanvasDocument(shapes: there.map { byID[$0.id] ?? $0 } + byID.values.filter { !known.contains($0.id) && !deleted.contains($0.id) })
        let shapes = target.shapes.layingOut(with: Array(byID.values), removing: deleted).over(document)
        return LinesOverShapes(edging, document: document, shapes: shapes, registry: registry, kept: (target.shapes, Set(byID.keys))).map { ($0, arrows) }
    }

    /// Draws an edge the run sent through a stand-in straight after all, the stand-in gone with the last such edge.
    private mutating func straighten(_ index: Int) {
        guard let id = edges[index].standIn?.id else { return }
        edges[index].standIn = nil
        edgesThrough[id]?.removeAll { $0 == index }
        guard edgesThrough[id]?.isEmpty == true else { return }
        items.removeAll { $0.record.id == id }
        madeStandIns.removeAll { $0.id == id }
    }

    /// The kind a stand-in for `target` is made as: the first, in plugin order, that can be made to
    /// stand for a shape and admits this one; nil if none does.
    func standInKind(for target: AnyShapeRecord) -> ShapeKind? {
        route?.kind(for: target, fulfilling: false)?.kind
    }

    /// How stand-ins are read and made, nil where nothing stands in.
    var route: StandInRoute? { standIns.map { StandInRoute($0, registry: registry) } }

    /// What the board holds that routing asks about, read the first time something asks.
    mutating func standInIndex(_ route: StandInRoute) -> StandInRoute.Index {
        if let standInIndex { return standInIndex }
        let index = route.index(of: target.document)
        standInIndex = index
        return index
    }

    /// The kind `via:` names, if it's one that can be made to stand for a shape.
    func standInKind(named word: String, _ statement: Statement, written: String) throws(DrawError) -> ShapeKind {
        try Self.standInKind(named: word, among: standIns, statement, written: written)
    }

    /// The same for whoever has the registry's stand-ins and no run (`canvas measure`).
    static func standInKind(named word: String, among standIns: StandIns?, _ statement: Statement,
                            written: String) throws(DrawError) -> ShapeKind {
        let makers = standIns?.makers ?? []
        guard let kind = makers.first(where: { $0.rawValue == word }) else {
            let key = EdgeKey.via.rawValue
            guard !makers.isEmpty else {
                throw DrawError(statement, .invalidValue, "\(written): \(key): \(word) isn't a kind of shape that stands for others",
                                hint: "no kind here is put beside a shape it stands for: leave \(key): out")
            }
            let guess = Suggestions.closest(to: word, among: makers.map(\.rawValue), limit: 1).first
            throw DrawError(statement, .invalidValue, "\(written): \(key): \(word) isn't a kind of shape that stands for others",
                            hint: (guess.map { "did you mean \($0)? " } ?? "") + "\(key): takes \((makers.map(\.rawValue) + [EdgeStatement.straight]).joined(separator: "|"))")
        }
        return kind
    }

    /// What to say when an arrow can't go to a shape on another board: a shape can be reached through a
    /// stand-in only if one can be made to stand for it, which a kind says only of some shapes (a
    /// reference, of a public one): a change that's a person's to make, so they're asked. Nil where
    /// nothing makes stand-ins, or there's no shape to say. `names` are the shapes as a message calls them
    /// (a title in quotes, or an id as written).
    static func standInHint(for names: [String], _ standIns: StandIns?) -> String? {
        guard let standIns, !names.isEmpty, let first = standIns.makers.first else { return nil }
        var needs: [String] = []
        for word in standIns.makers.compactMap({ standIns.needs($0) }) where !needs.contains(word) { needs.append(word) }
        let split = "split the script into a run for each board"
        let named = listed(names, or: true)
        guard let need = needs.first else {
            return "an arrow can't leave its board: it goes into \(indefinite(first)) standing for the shape on the other board, which can't stand for \(named); \(split)"
        }
        return "an arrow can't leave its board: it goes into \(indefinite(first)) standing for the shape on the other board, and only "
            + "\(indefinite(listed(needs, or: true))) shape can be stood for; ask the user to make \(named) \(need), or \(split)"
    }

    // MARK: Shapes elsewhere in the file

    /// The shape called `title` on a board other than the one the run draws on, among those the app
    /// can show (not on a board a delete of this script takes); nil if none is. One on the board the
    /// window shows is the one, as everywhere; two or more on one board, or on several none of which is
    /// the one shown, are `ambiguous_title` (`FileNames.beyond`, which a text's names are found by too).
    func farShape(called title: String, _ statement: Statement) throws(DrawError) -> FarShape? {
        guard let fileNames, let places = fileNames.places[title] else { return nil }
        let taken = deletedShapes.isEmpty ? [] : takenBoards.boards(owned: deletedShapes, in: editor.file)
        switch fileNames.beyond(title, among: places.filter { $0.board != target.board && !taken.contains($0.board) }) {
        case .none:
            return nil
        case .ambiguous(let message, let places):
            throw DrawError(statement, .ambiguousTitle, message, hint: fileNames.pathHint(for: places))
        case .shape(let place):
            return editor.file.record(place.id).map { FarShape(record: $0, board: place.board) }
        }
    }

    // MARK: Which connections are an edge

    /// What a connection's end is, for telling which edge it draws: the shape itself, or, if it's a
    /// stand-in whose record stands for exactly one shape (a direct one: a query may stand for several,
    /// so it never matches), that shape, and the stand-in. `standIns` is what stands in for what, nil
    /// where nothing does.
    private static func effective(_ id: ShapeID, in document: CanvasDocument,
                                  _ standIns: StandIns?) -> (id: ShapeID, standIn: (id: ShapeID, kind: ShapeKind)?) {
        guard let stood = StandInRoute.read(id, in: document, standIns) else { return (id, nil) }
        return (stood.shape, (id, stood.kind))
    }

    /// The connections among `connections` (a board's, as `document` has them) that are the edge from
    /// `from` to `to` (either way round, if `bothHeads`): drawn straight between them, or between one
    /// and a stand-in whose record stands for exactly the other. Never one between two stand-ins. The
    /// one rule for which arrows are an edge, whichever board it's asked of (the board the run draws on,
    /// or one it's choosing among: `Drawing.board(for:in:)`). With `identity` and `apart`, only those of the pair
    /// that hold what they write (nil: any of the pair).
    static func edgeMatches(from: ShapeID, to: ShapeID, bothHeads: Bool, among connections: [BoardConnection],
                            in document: CanvasDocument, standIns: StandIns?, identity: EdgeIdentity? = nil, apart: EdgeApart? = nil) -> [EdgeMatch] {
        var found: [EdgeMatch] = []
        for connection in connections {
            // Only an arrow that has one of the ends can be the edge, straight or through a stand-in
            // at its other end.
            guard connection.from == from || connection.from == to || connection.to == from || connection.to == to else { continue }
            let a = effective(connection.from, in: document, standIns), b = effective(connection.to, in: document, standIns)
            guard a.standIn == nil || b.standIn == nil else { continue }
            let forward = a.id == from && b.id == to
            let backward = bothHeads && from != to && a.id == to && b.id == from
            guard forward || backward else { continue }
            guard identity?.matches(connection.record) ?? true, apart?.matches(connection.record) ?? true else { continue }
            var standIn: (place: EdgePlace, id: ShapeID, kind: ShapeKind)?
            if let pill = a.standIn {
                standIn = (forward ? .from : .to, pill.id, pill.kind)
            } else if let pill = b.standIn {
                standIn = (forward ? .to : .from, pill.id, pill.kind)
            }
            found.append(EdgeMatch(connection: connection, standIn: standIn, reversed: !forward))
        }
        return found
    }

    /// The same for the board the run draws on, by the stand-ins it knows.
    func edgeMatches(from: ShapeID, to: ShapeID, bothHeads: Bool, among connections: [BoardConnection],
                     in document: CanvasDocument, identity: EdgeIdentity? = nil, apart: EdgeApart? = nil) -> [EdgeMatch] {
        Self.edgeMatches(from: from, to: to, bothHeads: bothHeads, among: connections, in: document, standIns: standIns, identity: identity, apart: apart)
    }

    /// The arrows of a pair an edge statement addresses (`candidates`: the pair's, by `edgeMatches`). A
    /// statement that writes no identity key addresses them all. One that writes some addresses those
    /// that hold what it writes; failing that, if what it writes isn't none and the pair has exactly
    /// one plain arrow, that arrow, which then takes it; failing that, none: a new arrow. `is: null`
    /// addresses the plain arrows alone. A run asks of the pair's arrows as the statements before it left them
    /// (`apply`): the plain arrow one statement typed is no longer plain for the next. What it writes of `apart` (a channel)
    /// narrows the pair's arrows first, the same way: those that hold it; failing that, the pair's one arrow that holds none
    /// of it (which then takes it, or is refused); failing that, none: another arrow.
    static func addressed(_ candidates: [EdgeMatch], by identity: EdgeIdentity?, apart: EdgeApart? = nil) -> [EdgeMatch] {
        var candidates = candidates
        if let apart {
            let held = candidates.filter { apart.matches($0.connection.record) }
            let plain = candidates.filter { apart.isPlain($0.connection.record) }
            candidates = !held.isEmpty ? held : plain.count == 1 ? plain : []
        }
        guard let identity else { return candidates }
        let exact = candidates.filter { identity.matches($0.connection.record) }
        guard exact.isEmpty, !identity.isNone else { return exact }
        let plain = candidates.filter { identity.isPlain($0.connection.record) }
        return plain.count == 1 ? plain : []
    }

    /// The arrows of the pair that a statement with this identity addresses (`addressed`), at the rows it names (`parts`:
    /// none for whole shapes): a key between two rows of a pair of tables is another edge than one between two others.
    func addressedMatches(from: ShapeID, to: ShapeID, bothHeads: Bool, among connections: [BoardConnection],
                          in document: CanvasDocument, identity: EdgeIdentity?, apart: EdgeApart? = nil,
                          parts: (from: PartID?, to: PartID?) = (nil, nil)) -> [EdgeMatch] {
        let atRows = edgeMatches(from: from, to: to, bothHeads: bothHeads, among: connections, in: document).filter { match in
            let emitted = registry.edges(of: match.connection.record).first(where: \.isConnection)
            var held = emitted?.parts ?? .none
            // An end dragged onto a row's stand-in may name no row of it: it reaches the row that one stands for.
            if let emitted {
                let rowStoodFor = { (id: ShapeID) in document[id].flatMap { self.standIns?.forwarding(of: $0)?.part } }
                held = EdgeParts(source: held.source ?? rowStoodFor(emitted.source), target: held.target ?? rowStoodFor(emitted.target))
            }
            return held == (match.reversed ? EdgeParts(source: parts.to, target: parts.from) : EdgeParts(source: parts.from, target: parts.to))
        }
        return Self.addressed(atRows, by: identity, apart: apart)
    }

    /// The kinds of what a connection's end stands for, if it's a stand-in standing for one shape:
    /// what a connection to it is made by (it takes what the shape does), none for any other end.
    /// `document` is the board as the run leaves it, the shape stood for found there, else among the
    /// shapes the run draws (a laid-out arrow is made over the ends alone, before they are drawn), else
    /// anywhere in the file.
    func standsFor(_ id: ShapeID, in document: CanvasDocument) -> [ShapeKind] {
        standsForShape(id, in: document).map { [$0.kind] } ?? []
    }

    /// The shape a connection's end stands for, if the end is a stand-in whose record stands for
    /// exactly one: found in `document`, else anywhere in the file.
    func standsForShape(_ id: ShapeID, in document: CanvasDocument) -> AnyShapeRecord? {
        let end = Self.effective(id, in: document, standIns)
        guard end.standIn != nil else { return nil }
        // `itemByID` files a shape that was there or is made under an id of its own, so one neither it nor the file has is looked for.
        return document[end.id] ?? itemByID[end.id].map { items[$0].record } ?? editor.file.record(end.id) ?? items.first { $0.record.id == end.id }?.record
    }

    /// The stand-in at one end of a connection, if its record stands for exactly one shape.
    func standIn(at id: ShapeID, in document: CanvasDocument) -> (id: ShapeID, kind: ShapeKind)? {
        Self.effective(id, in: document, standIns).standIn
    }

    // MARK: Routing an edge

    /// What an edge goes through, if the run makes a stand-in for it: nil when it's drawn straight
    /// (both ends on the board, and no `via:`), or an arrow like it is drawn already between the near
    /// end and a stand-in for the far one (it's found as the run applies). Else the stand-in is added to
    /// the run as a shape of its own, placed beside the end that stays: the end that's off the board
    /// the run draws on is stood for, or, with `via:`, the end.
    ///
    /// `parts`: the rows the ends name. An arrow to a row on another board is bound to a pill with the row on its binding: the pill
    /// for the row's shape (a column's table), or, for a row that stands alone (an endpoint), a pill of its own; found again by its
    /// rows, so a run again draws nothing twice.
    ///
    /// `far`: an edge on one board that `goesThroughStandIn` sends through a stand-in for its end (`routeUnconnectable`).
    mutating func routeEdge(_ edge: EdgeStatement, _ statement: Statement, written: String, from: EdgeEndFound, to: EdgeEndFound,
                            fromName: EndName, toName: EndName, via: ShapeKind?, identity: EdgeIdentity?, apart: EdgeApart? = nil,
                            parts: (from: PartID?, to: PartID?) = (nil, nil), implied: Bool = false, far isFar: Bool = false) throws(DrawError) -> NewStandIn? {
        let drawnTo = "\(written) is drawn to"
        let key = EdgeKey.via.rawValue
        let stoodFor: EdgePlace
        switch (from, to) {
        case (.away(let far), .away):
            throw severalBoards(said: fromName.said, on: far.board, statement, for: drawnTo)
        case (.away, .here):
            stoodFor = .from
        case (.here, .away):
            stoodFor = .to
        case (.here, .here):
            guard via != nil || isFar else {
                // Not drawn yet, and the pair's arrow but for what tells arrows apart: into the reference that arrow goes through, as
                // with `via:`.
                if apart != nil, !edge.isStraight, edge.share == nil, edge.placementWritten == nil,
                   let found = pairStandIn(from: from.id, to: to.id, bothHeads: edge.bothHeads, identity: identity, parts: parts),
                   addressedMatches(from: from.id, to: to.id, bothHeads: edge.bothHeads, among: standingConnections(at: [from.id, to.id]),
                                    in: target.document, identity: identity, apart: apart, parts: parts).isEmpty {
                    return found
                }
                // Nothing here sends it through a stand-in, so there is none to share or to place: but an edge drawn
                // through one already is the edge, and a run again says so (`connect`), and may place it again.
                let placed = edge.placementWritten, shares = edge.share != nil && edge.share != .own
                if shares || placed != nil {
                    let drawn = standingConnections(at: [from.id, to.id])
                    guard let pill = addressedMatches(from: from.id, to: to.id, bothHeads: edge.bothHeads, among: drawn, in: target.document,
                                                      identity: identity, apart: apart, parts: parts).lazy.compactMap(\.standIn).first else {
                        let kind = standInKinds.first
                        // Whether it would go through one isn't known until the run's shapes are placed.
                        let why = edge.isStraight ? "this one is drawn straight" : "this one doesn't say \(key):"
                        if !shares, let placed {
                            throw DrawError(statement, .invalidValue,
                                            "\(written): \(placed) places the \(kind ?? "stand-in") an edge goes through, and \(why)",
                                            hint: (kind.map { "write \(key): \($0) to put one there, or " } ?? "") + "leave \(placed) out")
                        }
                        let share = EdgeKey.share.rawValue
                        throw DrawError(statement, .invalidValue,
                                        "\(written): \(share): is for an edge that goes through \(kind.map(indefinite) ?? "a stand-in"), and \(why)",
                                        hint: (kind.map { "write \(key): \($0) to put one beside its start, or " } ?? "") + "leave \(share): out")
                    }
                    try placeAgain(pill, edge, said: pill.place == .from ? fromName.said : toName.said, statement)
                }
                return nil
            }
            stoodFor = .to
        }

        // Drawn already: between the near end and a stand-in that stands for exactly the other. It's the
        // edge whatever the stand-in's shape can be stood for now, and whether `via:` says so, so it's
        // looked for before anything is decided: a run again is `unchanged` (`connect`).
        let drawn = standingConnections(at: [from.id, to.id])
        let matches = addressedMatches(from: from.id, to: to.id, bothHeads: edge.bothHeads, among: drawn, in: target.document, identity: identity,
                                       apart: apart, parts: parts)
        if let pill = matches.lazy.compactMap(\.standIn).first {
            try placeAgain(pill, edge, said: pill.place == .from ? fromName.said : toName.said, statement)
            return nil
        }

        // `via:` puts the stand-in for the end beside the start, which isn't on this board.
        if let via, case .away(let far) = from {
            throw severalBoards(said: fromName.said, on: far.board, statement, for: drawnTo,
                                hint: "\(key): puts \(indefinite(via)) for the edge's end beside its start, which is on another board: write the edge in a run that draws there, or leave \(key): out")
        }
        let nearPlace = stoodFor.other
        guard case .here(let nearID, let nearItem) = nearPlace == .from ? from : to else {
            throw DrawError(statement, .internal, "\(written) has no end on the board it's drawn on")
        }
        let nearName = nearPlace == .from ? fromName : toName, standName = stoodFor == .from ? fromName : toName

        // The ends as shapes, each with the board it's on.
        func end(_ found: EdgeEndFound) -> EdgeEnd? {
            switch found {
            case .here(let id, let item): (item.map { items[$0].record } ?? target.document[id]).map { EdgeEnd(record: $0, board: target.board) }
            case .away(let far): EdgeEnd(record: far.record, board: far.board)
            }
        }
        guard let fromEnd = end(from), let toEnd = end(to) else {
            throw DrawError(statement, .internal, "\(written) names a shape that isn't on any board")
        }
        let standEnd = stoodFor == .from ? fromEnd : toEnd

        // Whether it goes through one, and as which kind.
        let kind: ShapeKind
        if let via {
            guard let standIns, standIns.admits(via, standEnd.record) else {
                // A stand-in at the end (a reference drawn by its query, named by its id) is stood for by none, being one.
                if let standIns, standIns.kinds.contains(standEnd.record.kind) {
                    throw DrawError(statement, .invalidValue,
                                    "\(written): \(key): \(via) can't stand for \(standName.said), \(indefinite(standEnd.record.kind)) that stands for others itself",
                                    hint: "leave \(key): out: an arrow into \(standName.said) is read as an arrow into what it stands for")
                }
                let needs = standIns?.needs(via)
                throw DrawError(statement, .invalidValue,
                                needs.map { "\(written): \(key): \(via) can't stand for \(standName.said): only \(indefinite($0)) shape can be stood for" }
                                          ?? "\(written): \(key): \(via) can't stand for \(standName.said)",
                                hint: (needs.map { "ask the user to make \(standName.said) \($0), or " } ?? "") + "leave \(key): out")
            }
            kind = via
        } else if isFar {
            guard let found = standInKind(for: standEnd.record) else { return nil }
            kind = found
        } else {
            guard !edge.isStraight else {
                throw severalBoards(said: standName.said, on: standEnd.board, statement, for: drawnTo,
                                    hint: "an arrow can't leave its board: leave \(key): \(EdgeStatement.straight) out")
            }
            guard Self.goesThroughStandIn(from: fromEnd, to: toEnd) else {
                throw severalBoards(said: standName.said, on: standEnd.board, statement, for: drawnTo)
            }
            guard let found = standInKind(for: standEnd.record) else {
                throw severalBoards(said: standName.said, on: standEnd.board, statement, for: drawnTo, hint: Self.standInHint(for: [standName.said], standIns))
            }
            kind = found
        }

        // Drawn straight already, which `via:` has asked to be through one: left as it is (`connect` says).
        guard matches.isEmpty else { return nil }

        // A row that stands alone (an endpoint) at the end stood for gets a pill of its own; any other row rides the binding.
        let standPart = stoodFor == .from ? parts.from : parts.to
        let row = standPart.flatMap { part -> PartName? in
            guard standIns?.makesRows(kind) == true, let named = registry.parts(of: standEnd.record)?.first(where: { $0.id == part }), named.standsAlone else { return nil }
            return named
        }

        // A pill left with no arrow is taken again where it still stands for this end, and its row.
        if let standing = options.standing[statement.line], stands(standing, for: standEnd.record.id, row: row?.id, kind: kind) {
            return NewStandIn(id: standing, place: stoodFor, kind: kind, shared: true)
        }

        // The arrows of one shape to one end go into one stand-in (five endpoints that read one table, two relationships of Ann's with
        // Acme), while it is still beside the shape, unless the edge says otherwise: `share: none`, `share: "A"`, a place or another
        // side for one of its own. A program's run says what goes into what itself, and only an identity it writes does here.
        let side = nearPlace == .from ? edge.fromSide : edge.toSide
        let mayShare = switch edge.share {
        case .any?: true
        case .own?, .beside?: false
        case nil: options.program ? identity != nil : identity != nil || edge.placementWritten == nil
        }
        if mayShare, let found = hostStandIn(nearID, for: standEnd.record, row: row?.id, kind: kind, at: identity == nil ? stoodFor : nil), stands(found, beside: nearID, on: edge.share == nil ? side : nil) {
            return NewStandIn(id: found, place: stoodFor, kind: kind, shared: true)
        }

        // `share:` reuses a stand-in for the same end rather than make another; a named host that has none
        // is refused, never silently given a stand-in of its own. Said by the edge's row (`shared`).
        let container = containerOfEnd(nearID, item: nearItem)
        if let share = edge.share, share != .own,
           let found = try sharedStandIn(share, for: standEnd.record, row: row?.id, kind: kind, place: stoodFor, container: container,
                                         written: written, standName: standName, near: (nearID, nearItem), statement) {
            return NewStandIn(id: found.id, place: stoodFor, kind: kind, shared: true, sharedWith: found.host)
        }

        // A program's run says what goes into what, but for an edge that is the pair's arrow but for what tells arrows apart (a second
        // channel between one row and one far table): into the reference that arrow goes through, the run's earlier edge's or the board's.
        if options.program, apart != nil, let found = pairStandIn(from: from.id, to: to.id, bothHeads: edge.bothHeads, identity: identity, parts: parts),
           found.place == stoodFor, found.kind == kind {
            return found
        }

        // An edge a value implies (a pasted table's key, a `columns:` line's `→`) shares a stand-in for the same far shape as
        // `share: true` would: the board's, or one this run made, so ten keys to one far table are one pill, as typed keys are.
        if implied, edge.share == nil,
           let found = try sharedStandIn(.any, for: standEnd.record, row: row?.id, kind: kind, place: stoodFor, container: container,
                                         written: written, standName: standName, near: (nearID, nearItem), statement) {
            return NewStandIn(id: found.id, place: stoodFor, kind: kind, shared: true)
        }

        // Said by the edge's row alone (`via`), with `via:` or without: a warning for each edge between
        // boards would bury the warnings that need reading.
        // The pill is called what the shape is: its title, else what Mentions calls it (a note with none is called by its words
        // or its values), else its kind's name.
        let called = standName.title ?? farLabel(of: standEnd.record)
        let label = row.map { $0.name(in: called) } ?? called
        let made = try addStandIn(kind, for: standEnd.record, row: row?.id, called: label, said: standName.said, beside: nearID, item: nearItem,
                                  from: nearPlace == .from ? parts.from : parts.to, level: standPart != nil && row == nil,
                                  title: nearName.plain, nearIs: nearPlace, side: side,
                                  placed: (edge.clauses, edge.container), seatedIn: container, far: isFar, statement)
        madeStandIns.append(MadeStandIn(id: made.id, stoodFor: standEnd.record.id, container: made.holder ?? container, kind: kind, row: row?.id))
        return NewStandIn(id: made.id, place: stoodFor, kind: kind)
    }

    // MARK: Sharing a stand-in

    /// The stand-in that an arrow of the pair, at these rows, runs into already, whatever it is told apart by: of the run's own
    /// edges first, then the board's.
    private mutating func pairStandIn(from: ShapeID, to: ShapeID, bothHeads: Bool, identity: EdgeIdentity?,
                                      parts: (from: PartID?, to: PartID?)) -> NewStandIn? {
        for other in (edgesByEnds[EdgeEnds(from: from, to: to)] ?? []).map({ edges[$0] })
        where other.from == from && other.fromPart == parts.from && other.toPart == parts.to {
            if let standIn = other.standIn { return NewStandIn(id: standIn.id, place: standIn.place, kind: standIn.kind, shared: true) }
        }
        let drawn = standingConnections(at: [from, to])
        return addressedMatches(from: from, to: to, bothHeads: bothHeads, among: drawn, in: target.document, identity: identity, parts: parts)
            .lazy.compactMap(\.standIn).first.map { NewStandIn(id: $0.id, place: $0.place, kind: $0.kind, shared: true) }
    }

    /// The board's connections at `ends` that the script doesn't delete, reading the board's if nothing has.
    private mutating func standingConnections(at ends: [ShapeID]) -> [BoardConnection] {
        _ = boardConnections()
        return connections(at: ends).filter { !deleted.contains($0.record.id) }
    }

    /// The kinds that can be made to stand for a shape, by name, for a message.
    private var standInKinds: [String] { (standIns?.makers ?? []).map(\.rawValue) }

    /// The innermost container of an end that stays on the board, a shape of the board or of the run: the
    /// frame it is in (a shape the script draws `in` one, else where a shape restated sits), nil for the
    /// board outside frames. Where a shape the script places lands by its placements isn't known here.
    func containerOfEnd(_ id: ShapeID, item: Int?) -> ShapeID? {
        let kinds = registry.containingKinds
        guard !kinds.isEmpty else { return nil }
        if let item {
            if let holder = items[item].holder { return holder.id }
            return items[item].existing.flatMap { target.document.container(of: $0.id, containingKinds: kinds) }
        }
        return target.document.container(of: id, containingKinds: kinds)
    }

    /// The shape a stand-in stands for: one this run made, or one the board has (a direct one, standing
    /// for exactly one shape).
    private func standingFor(_ id: ShapeID) -> ShapeID? {
        if let made = madeStandIns.first(where: { $0.id == id }) { return made.stoodFor }
        let end = Self.effective(id, in: target.document, standIns)
        return end.standIn == nil ? nil : end.id
    }

    /// Whether a stand-in, one this run made or one the board has, is of `kind` and stands for `end` (and `row` of it: nil for the
    /// shape as a whole).
    private func stands(_ pill: ShapeID, for end: ShapeID, row: PartID? = nil, kind: ShapeKind) -> Bool {
        let made = madeStandIns.first { $0.id == pill }
        let itsRow = made.map(\.row) ?? target.document[pill].flatMap { standIns?.forwarding(of: $0)?.part }
        return standingFor(pill) == end && itsRow == row && (made?.kind ?? target.document[pill]?.kind) == kind
    }

    /// Where the run leaves a shape: the box it places it at, or the one it has.
    func box(of id: ShapeID) -> CGRect? {
        items.first { $0.record.id == id }?.placed ?? target.shapes.geometry(of: id)?.bounds
    }

    /// Whether a stand-in, one the run places or one the board has, stands where an arrow may run straight to it from `near`, and on
    /// `side` of it where the edge names one.
    private func stands(_ pill: ShapeID, beside near: ShapeID, on side: EdgeSide?) -> Bool {
        guard let there = box(of: pill), let from = box(of: near) else {
            // Not placed yet: on the side the edge that made it names.
            let its = (edgesThrough[pill] ?? []).compactMap { edges[$0].from == near ? edges[$0].edge.fromSide : edges[$0].edge.toSide }.first
            return side == nil || side == its
        }
        let isThere = switch side {
        case .left?: there.maxX <= from.minX
        case .right?: there.minX >= from.maxX
        case .top?: there.maxY <= from.minY
        case .bottom?: there.minY >= from.maxY
        case nil: true
        }
        return isThere && Self.gap(there, from) <= PlacingStyle.connectable
    }

    /// The stand-in of `kind` for `end` that an arrow of `host` already runs into: of the run's own
    /// edges first (a stand-in one made or reused), then the board's (`StandInRoute.existing`). `at`: only an arrow it is that end of.
    private mutating func hostStandIn(_ host: ShapeID, for end: AnyShapeRecord, row: PartID? = nil, kind: ShapeKind, at place: EdgePlace? = nil) -> ShapeID? {
        for other in edges {
            guard let standIn = other.standIn, standIn.kind == kind, place == nil || standIn.place == place, (standIn.place == .from ? other.to : other.from) == host,
                  stands(standIn.id, for: end.id, row: row, kind: kind) else { continue }
            return standIn.id
        }
        guard let route else { return nil }
        let otherWay = place.map { place in connections(at: [host]).filter { (place == .to ? $0.to : $0.from) == host }.map(\.record.id) } ?? []
        return route.existing(for: end.id, row: row, kind: kind, sharing: .host(host), near: host, in: target.document, excluding: deleted.union(otherWay),
                              index: standInIndex(route))
    }

    /// The stand-in `share` names, if there is one: for `share: true`, a direct stand-in of `kind` for the
    /// same end, in the same container as the end that stays, which the board has (the nearest) or an
    /// earlier edge of the run made; for `share: "A"`, the one A's own arrow goes into, wherever on the
    /// board A is, `place` the end it stands for. Nil for `share: true` with none; a named host with none is refused.
    private mutating func sharedStandIn(_ share: EdgeShare, for end: AnyShapeRecord, row: PartID? = nil, kind: ShapeKind, place: EdgePlace,
                                        container: ShapeID?, written: String, standName: EndName, near: (id: ShapeID, item: Int?),
                                        _ statement: Statement) throws(DrawError) -> (id: ShapeID, host: String?)? {
        let key = EdgeKey.share.rawValue, boxes = target.shapes
        switch share {
        case .own:
            return nil
        case .any:
            if let route, let pill = route.existing(for: end.id, row: row, kind: kind, sharing: .any, container: container, in: target.document,
                                                    excluding: deleted, index: standInIndex(route),
                                                    away: box(of: near.id).map { from in { pill in boxes.frame(of: pill).map { Self.gap(from, $0) } ?? .infinity } }) {
                return (pill, nil)
            }
            if let made = madeStandIns.first(where: { $0.stoodFor == end.id && $0.row == row && $0.kind == kind && $0.container == container }) {
                return (made.id, nil)
            }
            return nil
        case .beside(let host):
            var hostID: ShapeID?
            // The host as a message calls it, and as the row (`sharedWith`) does.
            var hostSaid = "", hostPlain = ""
            switch host {
            case .path(let text):
                let path = try folded(text, statement)
                (hostSaid, hostPlain) = (path.written, path.last)
                switch try find(path: text, statement, for: "\(written): \(key): names") {
                case .item(let index)?:
                    hostID = items[index].record.id
                case .shape(let record)?:
                    hostID = record.id
                case .board?, .view?, .origin?:
                    break
                case nil:
                    throw skip()
                }
            case .title(let text):
                let title = try folded(text, statement)
                (hostSaid, hostPlain) = (quoted(title), title)
                let drawn = itemsByTitle[title] ?? []
                if drawn.count > 1 { throw ambiguous(quoted(title), drawn.map(ShapeItem.Found.item), statement) }
                if let index = drawn.first {
                    hostID = items[index].record.id
                } else if unresolved.contains(title) {
                    throw skip()
                } else if let record = try boardShape(called: title, statement) {
                    hostID = record.id
                }
                guard hostID != nil else { throw notFound(title, statement, for: "\(written): \(key): names", elsewhere: false) }
            case .id(let text):
                let id = try shapeID(text, statement), mark = host.written
                if let index = itemByID[id] {
                    hostID = id
                    (hostSaid, hostPlain) = (items[index].title.map(quoted) ?? mark, items[index].title ?? mark)
                } else if unresolvedIDs.contains(id) {
                    throw skip()
                } else {
                    let shape = try fileShape(withID: id, written: mark, statement)
                    if isDeleted(id, on: shape.board) { throw deletedID(mark, statement, for: "\(written): \(key): names") }
                    guard shape.board == target.board else {
                        throw severalBoards(said: mark, on: shape.board, statement, for: "\(written): \(key): names")
                    }
                    hostID = id
                    let title = Drawing.title(of: shape.record, names: names, naming: naming, registry: registry)
                    (hostSaid, hostPlain) = (title.map(quoted) ?? mark, title ?? mark)
                }
            }
            guard let hostID else { throw DrawError(statement, .internal, "\(written): \(key): names no shape") }
            // The host's arrows: those of the run (a reference it made or shared), then the board's; the one on the same end of the
            // edge first, where the host has a reference each way.
            if let pill = hostStandIn(hostID, for: end, row: row, kind: kind, at: place) ?? hostStandIn(hostID, for: end, row: row, kind: kind) {
                return (pill, hostPlain)
            }
            throw DrawError(statement, .invalidValue, "\(written): \(key): \(hostSaid) has no \(kind) to \(standName.said) beside it",
                            hint: "draw an edge between \(hostSaid) and \(standName.said) above this line, in this run or an earlier one; or write \(key): true, or leave \(key): out")
        }
    }

    /// Adds a stand-in for `target`, called `label`, as a new shape of the run. Where its edge says
    /// where it goes (`placed`: the edge's placements and `in`), there, read and placed as a shape
    /// statement's are: kept to them, within what it's in, and pushed past what it lands on, the push
    /// said. Else beside the shape `near` (on the board, or the item of one the script draws): where
    /// `StandInRoute.spot` says, right of it where it's the start of the edge, left of it where it's
    /// the end, or on the side the edge names for it, at the end of the column of stand-ins a run
    /// before left there, kept clear of what's there, and giving way to what the script places; those
    /// beside one shape on one side are a list, `LayoutProblem.impliedListStep` apart. Either way it's
    /// put down in or out of the containers it lands on. Its id, and what holds it (`in "F"`, a frame).
    ///
    /// It's told where it sits (`StandIns.seat`: in the frame that holds it, at the top of the board an `in` names, else in
    /// `container`, the frame the shape beside it is in, else on the board), and shows where its shape is over the name, as a
    /// pick from the list does, however many shapes are called what its shape is: a pill made for one of two `index.ts` says
    /// which, and one for a title that is its shape's alone says where that is as well. Where its placements put it is a guess
    /// until it lands, as `share:`'s container is.
    private mutating func addStandIn(_ kind: ShapeKind, for target: AnyShapeRecord, row: PartID? = nil, called label: String, said: String,
                                     beside near: ShapeID, item: Int?, from nearRow: PartID? = nil, level: Bool = false, title nearTitle: String,
                                     nearIs place: EdgePlace, side: EdgeSide?,
                                     placed: (clauses: [Clause], container: ShapeName?), seatedIn container: ShapeID?, far isFar: Bool = false,
                                     _ statement: Statement) throws(DrawError) -> (id: ShapeID, holder: ShapeID?) {
        guard let route, var record = row.map({ route.standIns.make(kind, standingFor: target.id, row: $0, label: label) })
                ?? route.standIns.make(kind, standingFor: target.id, label: label), record.box != nil else {
            throw DrawError(statement, .internal, "\(indefinite(kind)) couldn't be made to stand for \(said)")
        }
        // A program's run puts it exactly where it says, as a shape statement's shape (`DrawOptions.places`, by the edge's line): not
        // where an edge a shape's values imply is on the shape's own line, which is the shape's place (a pasted table's key's pill
        // was put on the table).
        let onShapesLine = script.statements.contains { line in
            if case .shape = line.body { return line.line == statement.line }
            return false
        }
        let exact = onShapesLine ? nil : options.places[statement.line]
        if !placed.clauses.isEmpty || placed.container != nil || exact != nil {
            let size = record.box!.size
            var standIn = ShapeItem(statement: statement, shape: ShapeStatement(word: kind.rawValue, clauses: placed.clauses, container: placed.container),
                                    kind: kind, title: nil, existing: nil, record: record, size: size, room: size)
            standIn.standsFor = said
            standIn.exact = exact
            items.append(standIn)
            let index = items.count - 1
            try hold(index)
            try contain(index)
            // In the frame that holds it; `in` a subboard, at the top of its board; else beside the end, in its frame.
            let seat = items[index].holder?.id ?? (placed.container == nil ? container : nil)
            var seated = items[index].record
            route.standIns.seat(&seated, at: .file(container: seat, board: self.target.board), in: self.target.shapes)
            if let size = seated.box?.size {
                items[index].record = seated
                items[index].size = size
                items[index].room = size
            }
            try resolveTargets(index)
            return (record.id, items[index].holder?.id)
        }
        route.standIns.seat(&record, at: .file(container: container, board: self.target.board), in: self.target.shapes)
        let size = record.box!.size
        let found: ShapeItem.Found
        if let item {
            found = .item(item)
        } else if let nearRecord = self.target.document[near] {
            found = .shape(nearRecord)
        } else {
            throw DrawError(statement, .internal, "\(nearTitle) isn't on the board the reference is drawn on")
        }
        // Where a run before left a column of stand-ins there it goes next in it, a step past its end and
        // lined up with it as the list was; not beside a shape this run moves (it wouldn't be beside it
        // any more), nor past a stand-in it moves.
        let moves = item.map { items[$0].moves } ?? false
        let spot = route.spot(beside: near, edgeIs: place, side: side, in: self.target, excluding: deleted,
                              staying: { !moves && !self.movesWithRun($0) }, index: standInIndex(route))
        let end = spot.after.flatMap { self.target.document[$0] }
        let clauses = spot.clauses(near: nearTitle, after: end.map { named($0) })
        let targets: [[ShapeItem.Found]] = end.map { end in clauses.map { _ in [.shape(end)] } } ?? [[found]]
        var standIn = ShapeItem(statement: statement, shape: ShapeStatement(word: kind.rawValue, clauses: clauses), kind: kind, title: nil,
                                existing: nil, record: record, size: size, room: size)
        standIn.targets = targets
        standIn.standsFor = said
        standIn.implied = true
        // Naming no side, or once the run's shapes are placed: with the others beside the shape (`landPills()`).
        if side == nil || isFar {
            standIn.joined = ShapeItem.Joined(near: item.map { items[$0].record.id } ?? near, row: nearRow, level: level, far: target.id, isStart: place == .from,
                                              side: side == nil ? nil : spot.direction, isAsked: !isFar)
        }
        items.append(standIn)
        return (record.id, nil)
    }

    /// The stand-in an edge drawn already goes through, put where the edge now says (its placements and `in`), as a shape restated
    /// with placements is: refused where it's read-only, pushed and said as one. It has no title for a script to restate it by, so
    /// its edge's words are the only ones for it. Left where it is by an edge that says nothing of where, or that takes whichever
    /// is there (`share:`); and by the second of two edges of a run that go through it, as where they share a new one.
    private mutating func placeAgain(_ pill: (place: EdgePlace, id: ShapeID, kind: ShapeKind), _ edge: EdgeStatement, said: String,
                                     _ statement: Statement) throws(DrawError) {
        guard edge.share == nil, !edge.clauses.isEmpty || edge.container != nil, itemByID[pill.id] == nil,
              let record = target.document[pill.id], let box = record.box else { return }
        try writable(record, statement, named(record), so: "it can't be moved")
        var standIn = ShapeItem(statement: statement, shape: ShapeStatement(word: pill.kind.rawValue, clauses: edge.clauses, container: edge.container),
                                kind: pill.kind, title: nil, existing: record, record: record, size: box.size, room: box.size)
        standIn.standsFor = said
        let index = items.count
        items.append(standIn)
        itemByID[pill.id] = index
        try contain(index)
        // Told the frame it now sits in, as a new one is: it shows where its shape is from there.
        if let holder = items[index].holder, let standIns {
            var seated = items[index].record
            standIns.seat(&seated, at: .file(container: holder.id, board: target.board), in: target.shapes)
            if let size = seated.box?.size {
                items[index].record = seated
                items[index].size = size
                items[index].room = size
            }
        }
        try resolveTargets(index)
    }

    // MARK: Naming a stand-in

    /// A stand-in on the board, as a message names it (`standInSaid`), by the title of what it stands for, else what it calls that
    /// itself (the shape is gone, or has none); nil for any other shape.
    func standInName(_ record: AnyShapeRecord) -> String? {
        // Asked of the registry for a script that joins nothing and deletes nothing, which holds none of it (`standIns`).
        let standIns = self.standIns ?? registry.standIns
        guard let stood = StandInRoute.read(record.id, in: target.document, standIns) else { return nil }
        let title = (target.document[stood.shape] ?? editor.file.record(stood.shape)).flatMap { Drawing.title(of: $0, names: names, naming: naming, registry: registry) }
        guard let name = title ?? standIns.calls(record) else { return nil }
        return standInSaid(record.id, record.kind, for: quoted(name))
    }

    /// How a message names a stand-in, which has no title and may be one of several for one shape: by what it stands for and the arrow
    /// at it, `the reference to "tasks" from "Submit"."POST /a"`.
    func standInSaid(_ id: ShapeID, _ kind: ShapeKind, for standsFor: String) -> String {
        let from = arrowsStart(at: id).map { " from \($0.said)\($0.row.map(ShapeName.writtenRow) ?? "")" }
        return "the \(kind) to \(standsFor)\(from ?? "")"
    }

    /// The one shape the arrows at a stand-in join it to, as a message names it, with the row where they are all at one. Nil where
    /// they join it to several shapes (it is shared), or there are none.
    func arrowsStart(at standIn: ShapeID) -> (shape: ShapeID, said: String, row: String?)? {
        let starts = arrowStarts(at: standIn)
        guard var first = starts.first, starts.allSatisfy({ $0.shape == first.shape }) else { return nil }
        if !starts.allSatisfy({ $0.row == first.row }) { first.row = nil }
        return first
    }

    /// What each arrow at a stand-in joins it to, as a message names it, and the row: the run's edges', then those of the board's
    /// arrows the run leaves.
    func arrowStarts(at standIn: ShapeID) -> [(shape: ShapeID, said: String, row: String?)] {
        var found: [(shape: ShapeID, said: String, row: String?)] = []
        for place in edgesThrough[standIn] ?? [] {
            let edge = edges[place], atEnd = edge.standIn?.place == .from
            let row = atEnd ? edge.edge.toRow : edge.edge.fromRow
            found.append((atEnd ? edge.to : edge.from, (atEnd ? edge.toName : edge.fromName).said, row))
        }
        // A stand-in the run makes has no other arrows.
        guard target.document[standIn] != nil else { return found }
        for connection in connections(at: [standIn]) where !deleted.contains(connection.record.id) && (connection.from == standIn || connection.to == standIn) {
            let atEnd = connection.from == standIn, other = atEnd ? connection.to : connection.from
            guard let record = target.document[other] else { continue }
            let parts = edging?.parts(connection.record, registry) ?? (from: nil, to: nil)
            // An arrow a person drew between two stand-ins: the other is said by where it is, never by its own arrows in turn.
            let said = StandInRoute.read(other, in: target.document, standIns ?? registry.standIns) == nil ? named(record) : Drawing.location(of: record, in: target.shapes)
            found.append((other, said, rowName(atEnd ? parts.to : parts.from, at: other, in: target.document)))
        }
        return found
    }
}
