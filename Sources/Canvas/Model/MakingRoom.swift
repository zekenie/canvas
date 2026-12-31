import CoreGraphics
import Geometry

// Making room below a shape that grows (`MakesRoomAsItGrows`: a table gaining a row): a best effort, never a layout
// engine. When a step writes a shape of such a kind taller at rest, each shape below it in its container (or on the
// board) that its new bottom now reaches moves down by as much as its bottom went down, so the gap it had stays, and
// pushes what it reaches in turn, so a column moves down together. The same to the right for a shape the step widened to
// fit what it says (`Transaction.widenedByWords(_:)`: a line typed that reads longer), the shapes beside it that its new
// right edge comes too near moving right, so a row moves along together; read along the other axis, it's one algorithm
// (`RoomAxis`). A container whose members the push takes past its bottom, or its right edge, grows to hold them, and
// pushes in its own container the same way. Where it stops, the person takes over: read-only shapes never move and push
// nothing, a read-only container doesn't grow, a step moves at most `Style.roomMoves` shapes (one budget for both
// directions), shrinking pulls nothing back, and only what a step writes pushes (a fold, an editing view's waiting line and
// width, are views; a width a person gives with a handle or a key is no widening by words). Only down and right, only by
// the growth, never up or left.
extension Transaction {
    /// Makes room below and beside the shapes this transaction grew, so far, of the kinds that make room as they grow
    /// (`MakesRoomAsItGrows`): `editor.transact` runs it as the body finishes, before the commit, so the growth and the
    /// moves are one step under the step's own name; a body that reports what moved (`canvas draw`) runs it first and
    /// reads `madeRoom`. Each growth makes room once, however often it's asked. Nothing when `makesRoom` is off.
    ///
    /// A shape grew when its frame at rest (laid out without the values plugins set for it while it's handled,
    /// `editor.setLayoutInput`, and as a provider answers at rest, `LayoutReading.isResting`) reaches lower than it did
    /// when the transaction began, or than when this last made room for it, a move of its box aside; or reaches farther
    /// right, where the step says it widened it to fit what it says (`widenedByWords(_:)`). A shape this transaction put in
    /// or moved (other than by making room) places itself and grows nothing. Below a grown shape are the shapes in the same
    /// container (or on the board, with none) whose top was at or under its old bottom and that overlap it across (its
    /// widest, before and after): each whose top its new bottom comes nearer than `Style.roomReach` moves down by as much as
    /// its bottom went down (the larger, if two reach it), and pushes what it reaches the same way; one the step put in or
    /// moved too, if it comes to that, but one it placed against the growth already (`placedAgainstGrowth`) only by what
    /// pushed the shape above it. Beside a widened shape the same, to the right: the shapes whose left edge was at or past
    /// its old right edge that its new one comes nearer than `Style.roomReach` (or what its kind keeps beside it,
    /// `roomKeptBeside`), overlapping it up and down, a title's room above each counted (`Style.roomReach`, as the push
    /// below counts it), move right by as much as its right edge went. A container whose members it took past its bottom
    /// or its right edge (from inside it, less the gap) grows to hold them `Style.containerGap` inside, and pushes in its
    /// own container; innermost containers first. Read-only shapes stay, and push nothing; a read-only container
    /// doesn't grow; past `Style.roomMoves` shapes moved or grown, the rest stay. Returns what it moved this time, by
    /// how far: the shapes pushed, not what they carried (`translate` carries a container's contents, and arrows bound
    /// to them follow). O(the shapes it reaches) on the board shown once the editor keeps its index (the spatial grid
    /// finds them), else O(the level); nothing at all where nothing that makes room changed, and no pass along an axis
    /// where nothing grew along it.
    @discardableResult
    public mutating func makeRoom() -> [ShapeID: CGPoint] {
        let kinds = roomMakingKinds
        let held = grownToHold
        grownToHold = [:]
        guard makesRoom, !kinds.isEmpty || !held.isEmpty, didChange || !roomStated.isEmpty else { return [:] }
        let grown = changes.changed.union(roomStated).filter { id in
            guard !changes.moved.contains(id), !changes.added.contains(id), let record = document[id] else { return false }
            return kinds.contains(record.kind) && record.box != nil && !record.isOpaque && !placedHere(record)
        }
        guard !grown.isEmpty || !held.isEmpty else { return [:] }
        // Their growth at rest, each from its baseline: one context over the board as it began, one as it is now.
        var sources: [ShapeID?: [ShapeID: Growth]] = [:]
        for (id, growth) in held {
            guard let record = document[id] else { continue }
            sources[document.container(of: record, containingKinds: registry.containingKinds), default: [:]][id] = growth
        }
        if !grown.isEmpty {
            let before = restingShapes(over: startDocument, reading: { [startDocument, layout] in startDocument[$0] ?? layout?.shape($0) })
            let here = self
            let after = restingShapes(over: document, reading: { here.record(inFile: $0) }, writes: writes)
            for id in grown.sorted(by: { $0.description < $1.description }) {
                guard let record = document[id], let origin = record.box?.origin, let now = after.frame(of: record) else { continue }
                let was: CGRect
                if let baseline = roomBaselines[id] {
                    was = baseline.frame.offsetBy(dx: origin.x - baseline.origin.x, dy: origin.y - baseline.origin.y)
                } else if let old = startDocument[id], let oldOrigin = old.box?.origin, let frame = before.frame(of: old) {
                    was = frame.offsetBy(dx: origin.x - oldOrigin.x, dy: origin.y - oldOrigin.y)
                } else {
                    continue
                }
                roomBaselines[id] = (origin, now)
                // A width counts only where the step says its words gave it (`widenedByWords(_:)`), never one a person gave.
                let widens = widenedToFit.remove(id) != nil
                guard now.maxY > was.maxY + Self.roomEpsilon || widens && now.maxX > was.maxX + Self.roomEpsilon else { continue }
                let kept = registry.definition(for: record.kind) as? any MakesRoomAsItGrows
                sources[document.container(of: record, containingKinds: registry.containingKinds), default: [:]][id] =
                    Growth(was: was, now: now, keep: kept?.roomKeptBelow ?? 0, keepBeside: kept?.roomKeptBeside ?? 0, widens: widens)
            }
        }
        guard !sources.isEmpty else { return [:] }
        var pushed: [ShapeID: CGPoint] = [:], budget = Style.roomMoves
        // Innermost first: a container grown by what moved in it pushes at its own level after.
        while let level = sources.keys.max(by: { depth(of: $0) < depth(of: $1) }) {
            let growths = sources.removeValue(forKey: level)!
            let (moves, grownLevel) = makeRoom(in: level, for: growths, budget: &budget)
            for (id, delta) in moves { pushed[id] = (pushed[id] ?? .zero) + delta }
            if let level, let growth = grownLevel {
                let outer = document[level].flatMap { document.container(of: $0, containingKinds: registry.containingKinds) }
                sources[outer, default: [:]][level] = growth
            }
        }
        for (id, delta) in pushed {
            madeRoom[id] = (madeRoom[id] ?? .zero) + delta
            // What it pushed carries its baseline along, so it isn't taken for a move of its own.
            if let baseline = roomBaselines[id] { roomBaselines[id] = (baseline.origin + delta, baseline.frame.offsetBy(dx: delta.x, dy: delta.y)) }
        }
        return pushed
    }

    /// How far making room moved a shape, in world units: the push it was given and the pushes of the containers that
    /// carried it. Zero for a shape it didn't move.
    public func roomShift(of id: ShapeID) -> CGPoint {
        var shift = madeRoom[id] ?? .zero
        for holder in document.containers(of: id, containingKinds: registry.containingKinds) { shift = shift + (madeRoom[holder] ?? .zero) }
        return shift
    }

    /// The way room is made: down, for a shape that grew taller, or right, for one widened to fit what it says. The push is
    /// one algorithm, read along one axis and across the other: where a rect starts and ends along it, and the span it takes
    /// across, which reaches `Style.roomReach` farther at its start for the right push (the title's room over a card).
    fileprivate enum RoomAxis {
        case down, right

        func start(_ rect: CGRect) -> CGFloat { self == .down ? rect.minY : rect.minX }
        func end(_ rect: CGRect) -> CGFloat { self == .down ? rect.maxY : rect.maxX }
        func across(_ rect: CGRect) -> ClosedRange<CGFloat> {
            self == .down ? rect.minX...rect.maxX : (rect.minY - Style.roomReach)...rect.maxY
        }
        /// The band from `low` to `high` along it and `across` it, as a rect.
        func band(_ low: CGFloat, _ high: CGFloat, across span: ClosedRange<CGFloat>) -> CGRect {
            let along = max(high - low, 1), width = max(span.upperBound - span.lowerBound, 1)
            return self == .down ? CGRect(x: span.lowerBound, y: low, width: width, height: along) : CGRect(x: low, y: span.lowerBound, width: along, height: width)
        }
        /// A push of `distance` along it.
        func vector(_ distance: CGFloat) -> CGPoint { self == .down ? CGPoint(x: 0, y: distance) : CGPoint(x: distance, y: 0) }
    }

    /// A shape at a level of the push: its stored record, the frame it is pushed from, and how far it reaches across.
    fileprivate struct RoomNode {
        let record: AnyShapeRecord
        let frame: CGRect
        /// Across: the grown shape's widest, before and after (`RoomAxis.across`).
        let lower: CGFloat
        let upper: CGFloat
        /// How far its far edge went along the axis by itself (a growth), before any push.
        let growth: CGFloat
        /// The room it keeps clear past its new far edge as it grows (`Growth.keep`).
        var keep: CGFloat = 0
        /// Where it is in the stack: of two at one place, the one behind first.
        let order: Int
    }

    /// What the push at one level keeps as it goes, in one place the helpers share: the nodes made, the members of the level
    /// (built once, in the order of their starts), the shapes the step wrote, and the queue of shapes that push.
    @MainActor fileprivate final class RoomWork {
        var made: [ShapeID: RoomNode?] = [:]
        var members: [RoomNode] = []
        var membersBuilt = false
        var written: [RoomNode] = []
        var writtenBuilt = false
        var queue: [RoomNode] = []
        var queued: Set<ShapeID> = []
    }

    /// A shape's frame before and after it grew, in world units.
    struct Growth {
        var was: CGRect
        var now: CGRect
        /// The room its kind keeps clear below its new bottom (`MakesRoomAsItGrows.roomKeptBelow`); of a container grown, what
        /// `roomKept(belowGrown:)` says.
        var keep: CGFloat = 0
        /// The room its kind keeps clear beside its new right edge (`roomKeptBeside`); none for a container grown.
        var keepBeside: CGFloat = 0
        /// Whether a right edge that went right counts: the step widened it to fit what it says, or it is a container grown
        /// to hold what the push took past its edge.
        var widens = false
        /// Whether its container grows to hold it even from over its edge, where it hung before it grew.
        var isHeld = false

        /// How far its far edge went along `axis`.
        fileprivate func grew(along axis: RoomAxis) -> CGFloat {
            switch axis {
            case .down: now.maxY - was.maxY
            case .right: widens ? now.maxX - was.maxX : 0
            }
        }
        fileprivate func kept(along axis: RoomAxis) -> CGFloat { axis == .down ? keep : keepBeside }
    }

    /// Below this, in world units, a bottom that went down didn't (a layout's rounding).
    static var roomEpsilon: CGFloat { 0.001 }

    /// How many containers a level is in: the board's is 0.
    private func depth(of level: ShapeID?) -> Int {
        guard let level else { return 0 }
        return 1 + document.containers(of: level, containingKinds: registry.containingKinds).count
    }

    /// The room kept below a container as it grows: what one that keeps what it holds apart keeps below each thing in it
    /// (`ContentSpacing.below`), so what's pushed down has its name's room under the container's own edge; none otherwise.
    func roomKept(belowGrown kind: ShapeKind) -> CGFloat { registry.contentSpacing(of: kind)?.below ?? 0 }

    /// The push at one level, the shapes in `level` (a container, or the board for nil), for `growths` there: what it
    /// moved, by how far down and right, and how much `level` grew to hold them, if it did. Each axis is worked out over the
    /// level as it is (`pushes(along:)`) and the moves are made after, all at once, a shape both reach moving both ways.
    private mutating func makeRoom(in level: ShapeID?, for growths: [ShapeID: Growth], budget: inout Int) -> (moves: [ShapeID: CGPoint], grew: Growth?) {
        let epsilon = Self.roomEpsilon
        var counted: Set<ShapeID> = []
        var passes: [(axis: RoomAxis, push: [ShapeID: CGFloat], processed: [(node: RoomNode, moved: CGFloat)])] = []
        for axis in [RoomAxis.down, .right] where growths.values.contains(where: { $0.grew(along: axis) > epsilon }) {
            let (push, processed) = pushes(along: axis, in: level, for: growths, budget: &budget, counted: &counted)
            passes.append((axis, push, processed))
        }
        var moves: [ShapeID: CGPoint] = [:]
        for pass in passes { for (id, delta) in pass.push where delta > 0 { moves[id] = (moves[id] ?? .zero) + pass.axis.vector(delta) } }
        var byDelta: [[CGFloat]: Set<ShapeID>] = [:]
        for (id, delta) in moves { byDelta[[delta.x, delta.y], default: []].insert(id) }
        for (delta, ids) in byDelta.sorted(by: { ($0.key[1], $0.key[0]) < ($1.key[1], $1.key[0]) }) {
            _ = displaced(ids, by: CGPoint(x: delta[0], y: delta[1]))
        }
        // The container grows to hold what went down or right in it, from inside it, the gap inside its edge.
        guard let level, let holder = document[level], let edge = holder.box, !holds(holder), budget > 0 else { return (moves, nil) }
        var (right, bottom) = (edge.maxX, edge.maxY)
        let insets = registry.contentInsets(of: holder.kind)
        for pass in passes {
            for (node, moved) in pass.processed where pass.axis.end(node.frame) <= pass.axis.end(edge) + epsilon || growths[node.record.id]?.isHeld == true {
                let farther = pass.axis.end(node.frame) + moved + Style.containerGap + (pass.axis == .down ? insets.bottom : insets.right)
                if pass.axis == .down { bottom = max(bottom, farther) } else { right = max(right, farther) }
            }
        }
        guard right > edge.maxX + epsilon || bottom > edge.maxY + epsilon else { return (moves, nil) }
        update(level) {
            $0.box?.size.width += right - edge.maxX
            $0.box?.size.height += bottom - edge.maxY
        }
        guard let grownEdge = document[level]?.box, grownEdge.maxY > edge.maxY || grownEdge.maxX > edge.maxX else { return (moves, nil) }
        budget -= 1
        return (moves, Growth(was: edge, now: grownEdge, keep: roomKept(belowGrown: holder.kind), widens: true))
    }

    /// The push along `axis` at one level, for `growths` there: how far each shape it reaches goes, and the shapes that pushed
    /// (with how far each went along it, what a container is grown to hold). Worked out from the start: the grown shapes, the
    /// shapes their far edges reach, those pushed in turn, each taken in order of its start, so a shape's push is the largest
    /// that reaches it by the time it pushes. In a container each member is read once; on the board shown, with the editor's
    /// index kept, only the shapes in the band a shape reaches (the index's grid finds them) and those the step wrote. A shape
    /// moved here counts once against the budget, whichever axes move it (`counted`).
    private func pushes(along axis: RoomAxis, in level: ShapeID?, for growths: [ShapeID: Growth], budget: inout Int, counted: inout Set<ShapeID>)
        -> (push: [ShapeID: CGFloat], processed: [(node: RoomNode, moved: CGFloat)]) {
        let kinds = registry.containingKinds
        let reach = Style.roomReach, epsilon = Self.roomEpsilon
        var push: [ShapeID: CGFloat] = [:]
        var processed: [(node: RoomNode, moved: CGFloat)] = []
        let context = shapes
        let document = document
        let work = RoomWork()
        func node(_ record: AnyShapeRecord) -> RoomNode? {
            if let known = work.made[record.id] { return known }
            var node: RoomNode?
            if record.box != nil, let order = document.index(of: record.id) {
                if let growth = growths[record.id] {
                    let was = axis.across(growth.was), now = axis.across(growth.now)
                    node = RoomNode(record: record, frame: growth.was, lower: min(was.lowerBound, now.lowerBound), upper: max(was.upperBound, now.upperBound),
                                    growth: growth.grew(along: axis), keep: growth.kept(along: axis), order: order)
                } else if let frame = context.frame(of: record) {
                    let span = axis.across(frame)
                    node = RoomNode(record: record, frame: frame, lower: span.lowerBound, upper: span.upperBound, growth: 0, order: order)
                }
            }
            work.made[record.id] = .some(node)
            return node
        }
        // The shapes with a start from `low` to short of `high`, from the members of the level: found by halves in a
        // container's, whose members are read once; by the index's grid on the board shown, with those written by this step.
        func buildMembers() {
            guard !work.membersBuilt else { return }
            work.membersBuilt = true
            if let level {
                for id in document.contents(of: level, containingKinds: kinds) { if let record = document[id], let n = node(record) { work.members.append(n) } }
            } else {
                document.shapes.forEach { if document.container(of: $0, containingKinds: kinds) == nil, let n = node($0) { work.members.append(n) } }
            }
            work.members.sort { (axis.start($0.frame), $0.order) < (axis.start($1.frame), $1.order) }
        }
        let layout = layout, board = board, changes = changes, madeKeys = Array(madeRoom.keys)
        func candidates(from low: CGFloat, to high: CGFloat, across span: ClosedRange<CGFloat>) -> [RoomNode] {
            // The board shown, with the editor's index kept: the shapes it finds in the band, and those this step
            // wrote (it hasn't heard of them, or heard them where they were).
            if level == nil, !work.membersBuilt, let near = layout?.nearby?(board, axis.band(low, high, across: span)) {
                if !work.writtenBuilt {
                    work.writtenBuilt = true
                    for id in changes.changed.union(changes.added).union(madeKeys) {
                        if let record = document[id], document.container(of: record, containingKinds: kinds) == nil, let n = node(record) { work.written.append(n) }
                    }
                }
                var found: [RoomNode] = []
                var seen: Set<ShapeID> = []
                for id in near where seen.insert(id).inserted {
                    guard let record = document[id], document.container(of: record, containingKinds: kinds) == nil, let n = node(record) else { continue }
                    found.append(n)
                }
                for n in work.written where seen.insert(n.record.id).inserted { found.append(n) }
                return found.filter { axis.start($0.frame) >= low && axis.start($0.frame) < high }
            }
            buildMembers()
            var start = 0, end = work.members.count
            while start < end {
                let middle = (start + end) / 2
                if axis.start(work.members[middle].frame) < low { start = middle + 1 } else { end = middle }
            }
            var found: [RoomNode] = []
            var index = start
            while index < work.members.count, axis.start(work.members[index].frame) < high {
                found.append(work.members[index])
                index += 1
            }
            return found
        }
        // The queue of shapes that push, by start; a shape is queued once, when it first is reached.
        func enqueue(_ node: RoomNode) {
            guard work.queued.insert(node.record.id).inserted else { return }
            var start = 0, end = work.queue.count
            while start < end {
                let middle = (start + end) / 2
                if (axis.start(work.queue[middle].frame), work.queue[middle].order) > (axis.start(node.frame), node.order) { start = middle + 1 } else { end = middle }
            }
            work.queue.insert(node, at: start)
        }
        // Descending by start, so the next to push is the last.
        for id in growths.keys { if let record = document[id], let n = node(record) { enqueue(n) } }
        var stays: [ShapeID: Bool] = [:]
        var done: Set<ShapeID> = []
        while let current = work.queue.popLast() {
            let id = current.record.id
            done.insert(id)
            let moved = current.growth + (push[id] ?? 0)
            guard moved > epsilon else { continue }
            processed.append((current, moved))
            let farEdge = axis.end(current.frame)
            let low = farEdge - epsilon, high = farEdge + moved + max(reach, current.keep)
            for other in candidates(from: low, to: high, across: current.lower...current.upper) {
                let otherID = other.record.id
                // Placed against the growth already (draw's `below`): moved only by what pushed the shape before it. Else by the
                // growth, and further where the grown shape keeps room past it that the gap left is short of.
                let further = placedAgainstGrowth.contains(otherID)
                    ? (push[id] ?? 0) : max(moved, farEdge + moved + current.keep - axis.start(other.frame))
                guard further > epsilon, otherID != id, !done.contains(otherID), (push[otherID] ?? 0) < further,
                      min(current.upper, other.upper) - max(current.lower, other.lower) > 0 else { continue }
                if stays[otherID] == nil { stays[otherID] = holds(other.record) }
                guard stays[otherID] == false else { continue }
                if push[otherID] == nil, !counted.contains(otherID) {
                    guard budget > 0 else { continue }
                    budget -= 1
                    counted.insert(otherID)
                }
                push[otherID] = further
                enqueue(other)
            }
        }
        return (push, processed)
    }

    /// Whether this transaction put the shape in, or moved its box (other than by making room): where the step put it.
    private func placedHere(_ record: AnyShapeRecord) -> Bool {
        if placedElsewhere.contains(record.id) { return true }
        guard changes.changed.contains(record.id) || changes.added.contains(record.id) else { return false }
        guard let old = startDocument[record.id]?.box?.origin, let now = record.box?.origin else { return true }
        return now - roomShift(of: record.id) != old
    }

    /// Geometry lookups over `document`, a board as this transaction began or leaves it, laid out at rest: with no
    /// value a plugin set for a shape (`editor.setLayoutInput`: what it shows while it's handled), and none of the sizes
    /// the editor keeps (those are laid out with them); what a provider answers (`registrar.layoutInput`) counts.
    /// `reading` is a shape on any board of the file, as that context reads the file.
    /// `writes`: what the transaction wrote, for the board as it leaves it (`LayoutReading.changes`: a provider that answers from
    /// what a service keeps of the committed file reads what the step wrote besides, as a folded table's marks read a key the step
    /// drew); none for the board as it began.
    private func restingShapes(over document: CanvasDocument, reading: @escaping @MainActor (ShapeID) -> AnyShapeRecord?,
                               writes: [ShapeID] = []) -> ShapeContext {
        guard let layout else { return ShapeContext(document: document, registry: registry, camera: camera) }
        let here = self
        let source = LayoutSource(inputs: layout.inputs, sizes: layout.sizes, lend: layout.lend, shape: reading,
                                  board: { here.board(containing: $0) ?? layout.board($0) }, fileValues: { here.fileValues },
                                  isChanged: { _ in true }, writes: writes, run: LayoutSource.nextRun(), isResting: true)
        return ShapeContext(document: document, registry: registry, camera: camera, index: nil, layout: source)
    }
}
