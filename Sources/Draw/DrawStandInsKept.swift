import Canvas
import CoreGraphics
import DrawScript
import Topology

// The stand-ins a board has already, as a run goes on around them. Nobody wrote where most of them are, and a script can't see what it
// clashes with, so one gives way where the script would be refused for it, and one whose arrows all go to a shape the script moves goes
// with that shape.

/// A stand-in on the board the run may put elsewhere, with an arrow that joins it to a shape.
struct StandingStandIn {
    let record: AnyShapeRecord
    let arrow: BoardConnection
    /// Whether its arrows all join it to one shape.
    var isOwn = true

    /// The shape it is beside: the first its arrows join it to.
    var near: ShapeID { arrow.from == record.id ? arrow.to : arrow.from }
}

extension Drawing {
    /// Places every shape the script moves (`place(without:)`), the stand-ins that go with them out of their way; and where that can't
    /// be done for another in the way, again with all the board's out of the way, each that something then lands on landed elsewhere.
    mutating func place() throws(DrawError) {
        placeByValues()
        // A card nobody asked for goes where its edge says only where there's room: no script is refused for one, or has one pushed
        // elsewhere, so it's its name instead, and the rest is placed again.
        let before = self
        var cards = items.indices.filter(isCardUnasked), folded: [Int] = []
        while true {
            let small: [Int]
            do {
                try placeKeepingStandIns()
                small = cards.filter { !items[$0].pushedPast.isEmpty }
                guard !small.isEmpty else {
                    // An arrow ends at a row a card shows, which a pill has none of: as drawn, not as first laid in.
                    if !unfolded.isEmpty || items.contains(where: { standIns?.card($0.record) != nil }) { _ = provisionalConnections() }
                    return
                }
            } catch {
                self = before
                // The one refused, or else the one the fewest arrows go into.
                guard let least = cards.first(where: { items[$0].statement.line == error.line })
                    ?? cards.min(by: { edgesThrough[items[$0].record.id]?.count ?? 0 < edgesThrough[items[$1].record.id]?.count ?? 0 }) else { throw error }
                small = [least]
            }
            folded += small
            cards.removeAll(where: small.contains)
            self = before
            for index in folded { foldCard(index) }
        }
    }

    private mutating func placeKeepingStandIns() throws(DrawError) {
        let before = self
        var standing: [ShapeID: StandingStandIn]?, loose: Set<ShapeID> = []
        if items.contains(where: { $0.moves && $0.existing != nil }) {
            let there = standingStandIns()
            for pill in there.values where pill.isOwn && movesWithRun(pill.near) { loose.insert(pill.record.id) }
            standing = there
        }
        do {
            while true {
                // A shape that stayed where it is leaves its stand-ins there, in the way of what would land on one.
                let met = try place(without: loose, among: standing ?? [:], givingWay: false)
                guard !met.isEmpty else { return }
                self = before
                loose.subtract(met)
            }
        } catch {
            self = before
            let standing = standing ?? standingStandIns()
            guard loose.count < standing.count else { throw error }
            do { _ = try place(without: Set(standing.keys), among: standing, givingWay: true) } catch _ { throw error }
        }
    }

    /// The board's stand-ins for one shape that arrows join to others, but those the script deletes, names or places against, and those
    /// it may not change. None for a program's run, which says where its own go.
    private func standingStandIns() -> [ShapeID: StandingStandIn] {
        guard !measuring, !options.program, edging != nil, items.contains(where: \.moves) else { return [:] }
        let kinds = registry.standIns.kinds
        var there: [ShapeID: AnyShapeRecord] = [:]
        for record in target.document.shapes where kinds.contains(record.kind) && !deleted.contains(record.id) && itemByID[record.id] == nil {
            if !target.isReadOnly(record), StandInRoute.read(record.id, in: target.document, registry.standIns) != nil { there[record.id] = record }
        }
        guard !there.isEmpty else { return [:] }
        for case .shape(let record) in items.flatMap(\.targets).joined() { there[record.id] = nil }
        var found: [ShapeID: StandingStandIn] = [:]
        for arrow in connectionsNow() where !deleted.contains(arrow.record.id) && arrow.from != arrow.to {
            for (id, other) in [(arrow.from, arrow.to), (arrow.to, arrow.from)] {
                guard let record = there[id] else { continue }
                found[id, default: StandingStandIn(record: record, arrow: arrow)].isOwn = found[id].map { $0.isOwn && $0.near == other } ?? true
            }
        }
        return found
    }

    /// Once the script's shapes are placed, without the stand-ins of `loose` in their way: one whose shape moved goes as far, where
    /// there is room, else lands again beside it (`landPills`), and so does one a shape landed on where they are `givingWay`. Where they
    /// aren't, answers those a shape landed on and whose own stays, having moved none.
    mutating func bringStandIns(_ loose: Set<ShapeID>, among standing: [ShapeID: StandingStandIn], givingWay: Bool) -> Set<ShapeID> {
        guard !loose.isEmpty else { return [] }
        let carried = carriedShapes(), placed = items.filter { $0.free != nil }
        /// What the run put on `rect`, but the shape the stand-in is beside, and a container that holds both.
        func on(_ rect: CGRect, beside near: ShapeID) -> ShapeItem? {
            let kept = rect.insetBy(dx: -LayoutProblem.horizontalClearance, dy: -LayoutProblem.impliedListStep)
            return placed.first { item in
                guard let box = item.placed, item.record.id != near, carried[near]?.id != item.record.id || !box.contains(rect) else { return false }
                return box.intersects(registry.isContainer(item.record) ? rect : kept)
            }
        }
        var met: Set<ShapeID> = [], moving: [(pill: StandingStandIn, spot: (rect: CGRect, above: [ShapeID])?, statement: Statement)] = []
        for record in target.document.shapes where loose.contains(record.id) {
            // One in a container the run moves goes with it already.
            guard let pill = standing[record.id], carried[record.id] == nil, let rect = target.shapes.frame(of: record.id) else { continue }
            let mover = carried[pill.near]?.id ?? pill.near
            if pill.isOwn, let item = placed.first(where: { $0.existing?.id == mover }), let to = item.placed?.origin, let from = target.shapes.frame(of: mover)?.origin, to != from {
                let there = rect.offsetBy(dx: to.x - from.x, dy: to.y - from.y)
                let above = on(there, beside: pill.near) == nil ? holders(of: there, without: loose) : nil
                moving.append((pill, above.map { (there, $0) }, item.statement))
            } else if let on = on(rect, beside: pill.near) {
                if givingWay { moving.append((pill, nil, on.statement)) } else { met.insert(record.id) }
            }
        }
        guard met.isEmpty else { return met }
        for (pill, spot, statement) in moving { put(pill, at: spot, statement) }
        return []
    }

    /// The containers wholly round `rect`, of what the run leaves on the board where it is, back to front: nil where something is on it.
    func holders(of rect: CGRect, without loose: Set<ShapeID>) -> [ShapeID]? {
        let gone = deleted.union(loose).union(carriedShapes().keys).union(items.compactMap { $0.free == nil ? nil : $0.existing?.id })
        guard let surroundings = Surroundings(on: target.board, moving: rect.size, carrying: Array(gone), in: editor) else { return nil }
        let there = surroundings.grid.obstacles(in: rect).filter { $0.rect.intersects(rect) }, shapes = surroundings.reading.document.shapes
        guard there.allSatisfy({ $0.rect.contains(rect) && shapes.indices.contains($0.id) && registry.isContainer(shapes[$0.id]) }) else { return nil }
        return there.map(\.id).sorted().map { shapes[$0].id }
    }

    /// Makes a stand-in of the board one of the run's shapes, at `spot`, or left to `landPills` where that is nil.
    mutating func put(_ pill: StandingStandIn, at spot: (rect: CGRect, above: [ShapeID])?, _ statement: Statement) {
        guard let box = pill.record.box, let room = target.shapes.frame(of: pill.record.id),
              let stood = StandInRoute.read(pill.record.id, in: target.document, registry.standIns)?.shape else { return }
        var item = ShapeItem(statement: statement, shape: ShapeStatement(word: pill.record.kind.rawValue), kind: pill.record.kind, title: nil, existing: pill.record,
                             record: pill.record, size: box.size, room: room.size)
        item.roomOffset = CGPoint(x: room.minX - box.minX, y: room.minY - box.minY)
        item.implied = true
        item.landsWhereFree = true
        item.standsFor = (target.document[stood] ?? editor.file.record(stood)).map { named($0) } ?? "a shape"
        let isStart = pill.arrow.from == pill.near, parts = edging?.parts(pill.arrow.record, registry) ?? (from: nil, to: nil)
        let joined = ShapeItem.Joined(near: pill.near, row: isStart ? parts.from : parts.to, level: (isStart ? parts.to : parts.from) != nil, far: stood,
                                      isStart: isStart, side: nil, isAsked: false)
        if let spot {
            (item.placed, item.zones, item.stood) = (spot.rect, spot.above, (spot.rect, spot.above, joined))
        } else {
            item.joined = joined
        }
        itemByID[pill.record.id] = items.count
        items.append(item)
    }
}
