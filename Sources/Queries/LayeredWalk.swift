import Canvas
import Topology

/// A breadth-first walk of a graph, a layer at a time: the one transitive walk the engine has, which
/// `:downstream-of` and `:upstream-of` (every shape a path of one edge or more reaches) and a reach
/// (`QueryState.reaches(_:)`, which asks what each shape's hop, ways and share are) both go by. The
/// caller says what a place steps to (an edge read off the snapshot, or a step query evaluated bound
/// to the place: the walk is async-free, so a caller that awaits drives it), and the walk keeps what
/// was met: each place's **hop** is its shortest distance from the starts (they are at hop 0), and
/// a place is never met twice, so a cycle ends where it began.
///
/// **A place** is a shape as a whole, or one of its rows that stands alone (`PartName.standsAlone`: an API's endpoint). An
/// edge's end may be at a row, so a path that comes in at such a row goes on from that row, and the rest of what its shape does
/// is not on it. A row that is read with its shape (a table's column) is no place of its own: an edge at one is at its shape.
/// What is followed from a place, either way round:
/// - from a row, the edges at it, and those at its shape as a whole, which are said of each of its rows;
/// - from a shape as a whole, the edges at it, and those at any of its rows that stand alone;
/// - an edge at a row read with its shape (a key, from a column) only from a start, and from a shape come to along another
///   such edge: from a table its keys are followed, table to table, and a path that comes to a table some other way ends there
///   and doesn't wander off along them.
///
/// A query may start at any row it names (`:downstream-of(#<id>::part(<column>))`), one read with its shape too: at the edges
/// there, and at those at its shape as a whole.
///
/// The walk keeps which shapes the last is so of (`followsReadRows(of:)`); which edge is which, `Evaluation.follows` says. A
/// shape come to some other way first, and along such an edge later, is stepped from again then, for those alone: its hop stays
/// the shortest way to it at all. And a row of a shape come to as a whole before was met with it: nothing new leaves it.
struct LayeredWalk {
    /// What a place steps to: each place, and whether an edge at a row read with the shape stepped from leads there.
    typealias Steps = [PartAddress: Bool]

    /// A place the walk met, or a start.
    struct Met {
        let place: PartAddress
        /// Its shortest distance from the starts; theirs is 0.
        let hop: Int
        /// What reaches it of what left the starts, for a walk that shares it out (`meet(_:from:)`): 1 for a start and at hop 1,
        /// and past it the sum, over the places of the layer before that step to it, of their share divided by how many places
        /// of its layer each steps to, so it divides among what a place reaches and adds up where paths meet.
        fileprivate(set) var share: Double
    }

    /// The starts, then every place met, in the order they were: nearest layer first.
    private(set) var met: [Met] = []
    /// The places of the layer being stepped from, each by where it is in `met`.
    private(set) var frontier: [Int] = []
    /// The hop the places met from `frontier` get.
    private(set) var layer = 1
    /// Every step from a place to one met from its layer, each by where it is in `met`, for a walk that shares: what a shape's
    /// ways in are counted from.
    private(set) var steps: [(from: Int, to: Int)] = []
    private var index: [PartAddress: Int] = [:]
    private var next: [Int] = []
    /// The layer from which the edges at the rows read with a shape are followed, for each shape they are.
    private var readRowsFrom: [ShapeID: Int] = [:]

    init(starts: some Sequence<PartAddress>) {
        for start in starts where index[start] == nil {
            index[start] = met.count
            frontier.append(met.count)
            met.append(Met(place: start, hop: 0, share: 1))
            if start.part == nil { readRowsFrom[start.shape] = 0 }
        }
    }

    /// What was met of a place: itself, or, for a row that wasn't, its shape as a whole, which it was met with.
    subscript(_ place: PartAddress) -> Met? {
        (index[place] ?? (place.part == nil ? nil : index[PartAddress(place.shape)])).map { met[$0] }
    }

    /// Whether the edges at the rows read with a shape are followed from a place of `frontier`: never from a row.
    func followsReadRows(of place: PartAddress) -> Bool {
        place.part == nil && (readRowsFrom[place.shape] ?? .max) <= layer
    }

    /// Notes that a place of `frontier` steps to `place`, for a walk that only wants the places met.
    mutating func meet(_ place: PartAddress, alongReadRow: Bool) {
        _ = arrive(at: place, alongReadRow: alongReadRow)
    }

    /// Notes all that the place at `from` in `met`, one of `frontier`'s, steps to, and shares what it has among them. A place
    /// met before the layer (an earlier one's, or a start) is left as it is, as is one of `from`'s own layer.
    mutating func meet(_ places: Steps, from: Int) {
        var children: [Int] = []
        for (place, alongReadRow) in places {
            if let at = arrive(at: place, alongReadRow: alongReadRow) { children.append(at) }
        }
        guard !children.isEmpty else { return }
        // A start's share goes whole to each place it steps to; past it, a place's divides among them.
        let passed = layer == 1 ? 1 : met[from].share / Double(children.count)
        for child in children {
            met[child].share += passed
            steps.append((from, child))
        }
    }

    /// Meets `place` at this layer's hop if it is new. Where it is in `met` if this layer met it, nil if one before did.
    private mutating func arrive(at place: PartAddress, alongReadRow: Bool) -> Int? {
        if place.part != nil, let whole = index[PartAddress(place.shape)], met[whole].hop < layer { return nil }
        let at: Int
        if let known = index[place] {
            at = known
        } else {
            at = met.count
            index[place] = at
            met.append(Met(place: place, hop: layer, share: 0))
            next.append(at)
        }
        if alongReadRow, place.part == nil, readRowsFrom[place.shape] == nil {
            readRowsFrom[place.shape] = layer + 1
            // One met before this layer isn't stepped from in the next: it is, again.
            if met[at].hop < layer { next.append(at) }
        }
        return met[at].hop == layer ? at : nil
    }

    /// Moves to the next layer: what was met is stepped from. False when nothing was.
    mutating func advance() -> Bool {
        frontier = next
        next.removeAll(keepingCapacity: true)
        layer += 1
        return !frontier.isEmpty
    }
}

// MARK: What is followed from a place

extension Evaluation {
    /// Whether a walk at `place` follows an edge whose end there is at `part` (nil: at the shape as a whole), as `LayeredWalk`
    /// has it; `readRows`, whether it follows those at the rows read with the shape.
    func follows(_ part: PartID?, from place: PartAddress, readRows: Bool) -> Bool {
        guard let part else { return true }
        if let row = place.part { return row == part }
        return readRows || standsAlone(part, of: place.shape)
    }

    /// The place an edge's end is, at `part` of `shape`: the row where it stands alone, else the shape as a whole.
    func place(_ shape: ShapeID, at part: PartID?) -> PartAddress {
        guard let part, standsAlone(part, of: shape) else { return PartAddress(shape) }
        return PartAddress(shape, part: part)
    }

    /// The edges a walk at `place` may follow (which of them it does, `follows` says), as `way` reads them: its shape's, and from a
    /// row only those at the row and at the shape as a whole, sorted out once for all of the shape's rows, so a path through each
    /// of them doesn't read every edge of the shape again each time.
    func edges(around place: PartAddress, _ way: EdgeDirection, types: EdgeTypeFilter) -> [Edge] {
        let topology = snapshot.topology
        guard let row = place.part else { return topology.edges(of: place.shape, way, types: types) }
        // One from the shape to itself is at two of its rows, one each way.
        if way == .either { return edges(around: place, .outgoing, types: types) + edges(around: place, .incoming, types: types) }
        let key = RowEdges(shape: place.shape, way: way, types: types, view: topology.view), byRow: [PartID?: [Edge]]
        if let sorted = edgesByRow[key] {
            byRow = sorted
        } else {
            byRow = Dictionary(grouping: topology.edges(of: place.shape, way, types: types)) { $0.part(at: place.shape, way) }
            edgesByRow[key] = byRow
        }
        return (byRow[row] ?? []) + (byRow[nil] ?? [])
    }

    /// Calls `body` with where each edge a walk follows from `place` leads, as `direction` reads it from there, and whether it
    /// leaves at a row read with the shape. A stand-in is what it stands for, so its edge to that leads to the row it is at, where
    /// the edge names none, and on along read rows' edges if they would be followed from the stand-in.
    func forEachStep(from place: PartAddress, readRows: Bool, _ direction: EdgeDirection, types: EdgeTypeFilter,
                     _ body: (PartAddress, _ alongReadRow: Bool) -> Void) {
        func read(_ way: EdgeDirection) {
            for edge in edges(around: place, way, types: types) {
                let part = edge.part(at: place.shape, way), far = way == .outgoing ? edge.target : edge.source
                guard follows(part, from: place, readRows: readRows) else { continue }
                let farPart = edge.otherPart(from: place.shape, way)
                if way == .outgoing, edge.origin == .standing {
                    body(self.place(far, at: farPart ?? place.part), readRows)
                } else {
                    body(self.place(far, at: farPart), part.map { !standsAlone($0, of: place.shape) } ?? false)
                }
            }
        }
        // Either way, an edge from a shape to itself leaves at one end and at the other.
        if direction != .incoming { read(.outgoing) }
        if direction != .outgoing { read(.incoming) }
    }

    /// Calls `body` with where each edge that `connection` (an arrow) carries ends (`.incoming`) or starts (`.outgoing`), as a path
    /// that goes along it comes in there, and whether it leaves its other end at a row read with the shape.
    func forEachEnd(of connection: ShapeID, _ direction: EdgeDirection, types: PlanEdgeTypes, _ body: (PartAddress, _ alongReadRow: Bool) -> Void) {
        for edge in snapshot.topology.edges(carriedBy: connection) where types.admitsConnection(edge) {
            let start = place(edge.source, at: edge.sourcePart), end = place(edge.target, at: edge.targetPart)
            if direction == .incoming {
                body(end, edge.sourcePart != nil && start.part == nil)
            } else {
                body(start, edge.targetPart != nil && end.part == nil)
            }
        }
    }
}

/// The edges of a shape some words follow one way, in a view: what is sorted by row (`Evaluation.edges(around:_:types:)`).
struct RowEdges: Hashable {
    let shape: ShapeID
    let way: EdgeDirection
    let types: EdgeTypeFilter
    let view: EdgeView
}

extension EdgeDirection {
    /// The same edge read from its other end.
    var reversed: EdgeDirection {
        switch self {
        case .outgoing: .incoming
        case .incoming: .outgoing
        case .either: .either
        }
    }
}
