import AppKit
import Canvas
import Topology
import Queries

/// What a told light was asked for and what was found (`ReachState.reach(of:downstream:upstream:)`), which `ReachState.light`
/// lights: its subjects, how many steps each way, and what each way leads to. Asked before anything is lit, so whoever
/// asks can decide where the view goes, and answer with what there is.
public struct ToldReach: Sendable, Equatable {
    /// What one way leads to, each with the hop it is at: 1 is one arrow away. A subject is never among them.
    public struct Found: Sendable, Equatable {
        /// The shapes, and the references the reach went into on the way to them.
        public var shapes: [ShapeID: Int] = [:]
        /// The shapes without the references that only stand for others of them, or for a subject: each thing once, the nearest first, then
        /// as they come in the file.
        public var things: [ShapeID] = []
        /// The arrows that run to them, each at the hop it leads to.
        public var arrows: [ShapeID: Int] = [:]
        /// The rows the reach came in at.
        public var rows: [PartAddress: Int] = [:]
    }

    /// The shapes, or rows of shapes, it is asked of; several have their reaches joined, each shape at its nearest hop.
    public private(set) var subjects: [PartAddress]
    /// How many steps were asked for to what the subjects point to: nil for none, `Int.max` for all.
    public let downstream: Int?
    /// The same to what points to them.
    public let upstream: Int?
    public private(set) var down = Found()
    public private(set) var up = Found()

    /// Each light's answer cut to its steps, by its place in the lights: what is landed.
    let answers: [Int: QueryReach]
    /// Every shape and arrow of the answers, on any board: what a change must touch to ask again.
    let matched: Set<ShapeID>
    /// `editor.revision` as it was asked.
    let revision: Int

    /// Made of the lights' answers off the main actor, as there may be thousands of shapes in them.
    @concurrent
    nonisolated static func made(of subjects: [PartAddress], downstream: Int?, upstream: Int?,
                                 answers: [(light: Int, direction: NeighborDirection, reach: QueryReach)], revision: Int, _ topology: TopologySnapshot?) async -> ToldReach {
        ToldReach(subjects: subjects, downstream: downstream, upstream: upstream, answers: answers, revision: revision, topology)
    }

    private init(subjects: [PartAddress], downstream: Int?, upstream: Int?, answers: [(light: Int, direction: NeighborDirection, reach: QueryReach)],
                 revision: Int, _ topology: TopologySnapshot?) {
        self.subjects = subjects
        self.downstream = downstream
        self.upstream = upstream
        self.revision = revision
        var kept: [Int: QueryReach] = [:], matched: Set<ShapeID> = []
        let whose = Set(subjects.map(\.shape))
        for (light, direction, reach) in answers {
            kept[light] = reach
            matched.formUnion(reach.ids)
            matched.formUnion(reach.carriers)
            let shapes = Dictionary(zip(reach.ids, reach.hops), uniquingKeysWith: min)
            let things = shapes.lazy.filter { topology?.isStandIn($0.key) { shapes[$0] != nil || whose.contains($0) } != true }
                .map { (id: $0.key, hop: $0.value, at: topology?.boardOrderKey(of: $0.key)) }
                .sorted { a, b in
                    guard a.hop == b.hop else { return a.hop < b.hop }
                    guard let at = a.at, let other = b.at else { return a.id.description < b.id.description }
                    return at < other
                }.map(\.id)
            let found = Found(shapes: shapes, things: things, arrows: Dictionary(zip(reach.carriers, reach.carrierHops), uniquingKeysWith: min),
                              rows: Dictionary(zip(reach.parts, reach.partHops), uniquingKeysWith: min))
            if direction == .downstream { down = found } else { up = found }
        }
        self.answers = kept
        self.matched = matched
    }

    /// What was found, under fewer subjects, until they are asked about.
    func asked(of subjects: [PartAddress]) -> ToldReach {
        var fewer = self
        fewer.subjects = subjects
        return fewer
    }

    /// The same question and the same things found.
    public static func == (a: ToldReach, b: ToldReach) -> Bool {
        a.subjects == b.subjects && a.downstream == b.downstream && a.upstream == b.upstream && a.down == b.down && a.up == b.up
    }
}

/// Why nothing could be asked: the editor has no query engine, or no Topology.
public struct ToldReachUnavailable: Error, Equatable {}

extension QueryReach {
    /// What is within `steps` of the start, without the subjects' own rows, and with no spared connections: a told light dims nothing.
    fileprivate func within(_ steps: Int, of subjects: [PartAddress]) -> QueryReach {
        let shapes = ids.indices.filter { hops[$0] <= steps }, runs = carriers.indices.filter { carrierHops[$0] <= steps }
        let whole = Set(subjects.filter { $0.part == nil }.map(\.shape)), own = Set(subjects)
        let rows = parts.indices.filter { partHops[$0] <= steps && !own.contains(parts[$0]) && !whole.contains(parts[$0].shape) }
        return QueryReach(ids: shapes.map { ids[$0] }, hops: shapes.map { hops[$0] }, ways: shapes.map { ways[$0] }, shares: shapes.map { self.shares[$0] },
                          parts: rows.map { parts[$0] }, partHops: rows.map { partHops[$0] }, partShares: rows.map { partShares[$0] },
                          carriers: runs.map { carriers[$0] }, carrierHops: runs.map { carrierHops[$0] }, carrierShares: runs.map { carrierShares[$0] },
                          spared: [], revision: revision)
    }
}

extension ReachState {
    /// What `subjects` lead to (`downstream` steps) and what leads to them (`upstream` steps), by the lights that say which way
    /// they run (`NeighborLight.direction`): the hover's own walk (`queries.reaches`), cut at those steps. A subject is a shape,
    /// or a row of one (from which the first step is the one a hover of the row takes), on any board of the file; a way with
    /// nil, or no steps, or no light, finds nothing. Throws where the engine refuses (a subject that is gone) or there is none.
    public func reach(of subjects: [PartAddress], downstream: Int?, upstream: Int?) async throws -> ToldReach {
        try await asking(of: subjects, downstream: downstream, upstream: upstream)()
    }

    /// The same, for whoever doesn't hold the editor as it waits, as the told light: a call that waits holds its service, whose own timers would
    /// then find it past its editor, the file closed meanwhile. What this gives back holds neither.
    func asking(of subjects: [PartAddress], downstream: Int?, upstream: Int?) throws -> @MainActor () async throws -> ToldReach {
        var seen: Set<PartAddress> = []
        let places = subjects.filter { seen.insert($0).inserted }
        var asked: [(light: Int, direction: NeighborDirection, steps: Int)] = []
        for (index, light) in lights.enumerated() {
            guard light.isListed, let direction = light.direction, let steps = direction == .downstream ? downstream : upstream, steps > 0, !places.isEmpty
            else { continue }
            asked.append((index, direction, steps))
        }
        let requests = asked.map { asked in
            let light = lights[asked.light], first = places[0]
            return QueryReachRequest(step: light.query(":scope"), between: light.between?(":scope"), starts: places,
                                     strength: { hop, share in ReachStyle.strength(hop: hop, share: ReachStyle.counted(share, from: first)) })
        }
        let queries = editor.queries, now = editor.revision
        if !asked.isEmpty, queries == nil || editor.topology == nil { throw ToldReachUnavailable() }
        return { [weak editor] in
            var answers: [(light: Int, direction: NeighborDirection, reach: QueryReach)] = []
            var revision = now
            if let queries, !asked.isEmpty {
                for (asked, answer) in zip(asked, await queries.reaches(requests)) {
                    let reach = try answer.get()
                    revision = min(revision, reach.revision)
                    answers.append((asked.light, asked.direction, reach.within(asked.steps, of: places)))
                }
            }
            guard editor != nil else { throw ToldReachUnavailable() }
            return await .made(of: places, downstream: downstream, upstream: upstream, answers: answers, revision: revision, editor?.topology?.snapshot())
        }
    }

    // MARK: The told light

    /// Lights what was told, in the lights' colors and rings, as a hover does but with no dim and all of it bright enough to be seen
    /// (`ReachStyle.told`): the nearest at once, each further step after `ReachStyle.pulseStep`. It replaces an earlier one, and stands
    /// over a pin's light until `darken`; a hover that lights something is shown in its place while it lasts. The subjects, and what stands
    /// for them, are left to whoever told it to mark. It is nobody's selection and writes nothing.
    ///
    /// `landed` hears each time it is lit (once here, and on each board shown after; again when the file changes), with what of it can't be
    /// seen from the board shown.
    public func light(_ told: ToldReach, landed: @escaping @MainActor ([ToldReach.Elsewhere]) -> Void = { _ in }) { toldLight.light(told, landed: landed) }

    /// Lets the told light go, as a hover's lights go (`ReachStyle.release`); a pin's is back then.
    public func darken() { toldLight.darken() }

    /// What the light that runs one way is drawn in; nil without one.
    public func color(of direction: NeighborDirection) -> NSColor? { lights.first { $0.direction == direction && $0.serves != .rows }?.color }

    /// What the told light that is on was asked and found; nil while none is.
    public var told: ToldReach? { toldLight.question }

    /// What the told light lights on the board shown, shapes and arrows, each with its nearest hop, so whoever told it can keep
    /// its own drawing clear of them: all of them from when it lands, however far the pulse has come. Empty while none is on, and
    /// until it has landed. What stands for a subject is not among them.
    public var toldHops: [ShapeID: Int] { toldLight.landing?.hops ?? [:] }
}
