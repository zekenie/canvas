import CoreGraphics
import Geometry

// Lining up: a container whose kind keeps its contents in a line (`ShapeContaining.contentLine`) has them stand one under another
// from its top, the front-most first, and is as big as that. The order is the stack's, so putting one elsewhere in the line is
// restacking it, and nothing but the stack and the boxes is stored. A step that touched such a container (put something in it, took
// something out, made something in it another size, restacked it) puts it right as it finishes, inside `makeRoom()`, which then makes
// room for what the container grew by: whatever wrote the board, a drag, a key, a paste or a program, never lines anything up itself.
// What a press is carrying (`CanvasEditor.lifted`) is left where the pointer has it, its place in the line kept, until it's let go.
extension Transaction {
    /// The containers on this board whose line may be out of order: those this transaction said so of (`unlined`), those it wrote or
    /// put in, and those that hold, or held, a shape it wrote, put in or took out. O(what it changed); none without a kind that keeps a line.
    mutating func takeUnlined() -> Set<ShapeID> {
        guard !registry.liningKinds.isEmpty else { return [] }
        var found = unlined
        unlined = []
        let document = document, registry = registry
        func note(_ id: ShapeID?) {
            if let id, !found.contains(id), let record = document[id], registry.contentLine(of: record) != nil { found.insert(id) }
        }
        for id in changes.changed.union(changes.added) where !lifted.contains(id) {
            note(id)
            note(document[id]?.container)
            note(startDocument[id]?.container)
        }
        for id in changes.removed { note(startDocument[id]?.container) }
        return found.filter { document[$0] != nil }
    }

    /// Has each shape this step brought into one of `lines` from anywhere else be the size its kind is in a line (`FitsLines`), before
    /// the line is stood up by it. Not one whose size the step gives (`givesSize(_:)`), a read-only one, or what a press is carrying; nor
    /// anything where the body puts every shape at the size it will have (`makesRoom` off). O(what it changed).
    mutating func fitArrivals(in lines: Set<ShapeID>) {
        guard makesRoom, !lines.isEmpty, !registry.lineFitters.isEmpty else { return }
        for id in changes.changed.union(changes.added).subtracting(lifted).subtracting(sizesGiven) {
            guard let record = document[id], let holder = record.container, lines.contains(holder), origin(of: id) != .container(holder),
                  let line = document[holder].flatMap({ registry.contentLine(of: $0) }), !isReadOnly(record) else { continue }
            let fitted = registry.fitted(record, to: line)
            if fitted != record { update(id) { $0 = fitted } }
        }
    }

    /// Stands what `id` holds in its line, and makes it as big as the line: how much that changed it, nil for not at all. What moves
    /// takes along what it holds, read-only or not, as a container's contents go where it goes; a read-only container stays as it is.
    /// O(what it holds).
    mutating func lineUp(_ id: ShapeID) -> Growth? {
        guard let holder = document[id], let edge = holder.box, !holds(holder) else { return nil }
        var moves: [(id: ShapeID, delta: CGPoint)] = [], size = edge.size
        do {
            // One context reads them, let go before anything moves.
            let context = shapes
            guard let standing = StandingLine(in: holder, reading: context) else { return nil }
            let items = zip(standing.ids, standing.frames).map { id, frame in
                ContentLine.Item(size: frame.size, over: document[id].map { registry.roomOver($0, in: context) } ?? 0)
            }
            guard let laid = registry.laidOut(items, inLineOf: holder.kind) else { return nil }
            for (index, member) in standing.ids.enumerated() where !lifted.contains(member) {
                let delta = edge.origin + laid.frames[index].origin - standing.frames[index].origin
                if abs(delta.x) > Self.roomEpsilon || abs(delta.y) > Self.roomEpsilon { moves.append((member, delta)) }
            }
            size = laid.container
        }
        let wasCarrying = carrying
        carrying.formUnion(moves.lazy.map(\.id))
        for (member, delta) in moves {
            for moved in displaced([member], by: delta) { linedUp[moved] = (linedUp[moved] ?? .zero) + delta }
        }
        carrying = wasCarrying
        guard abs(size.width - edge.width) > Self.roomEpsilon || abs(size.height - edge.height) > Self.roomEpsilon else { return nil }
        update(id) { $0.box?.size = size }
        guard let now = document[id]?.box, now != edge else { return nil }
        return Growth(was: edge, now: now, keep: roomKept(belowGrown: holder.kind), widens: true)
    }

    /// Puts what was let go in `container`, which keeps a line, among what stands there: after those whose middle it is below, together, in
    /// the order they lie (`frames`, as they were let go). The line is stood up again as the step finishes, though nothing here changed:
    /// let go in the place it had, a shape goes back to it.
    mutating func stand(_ ids: [ShapeID], in container: ShapeID, from frames: [CGRect]) {
        unlined.insert(container)
        guard let holder = document[container], let standing = StandingLine(in: holder, leaving: Set(ids), reading: shapes) else { return }
        let union = frames.reduce(CGRect.null) { $0.union($1) }
        let put = zip(ids, frames).sorted { ($0.1.midY, $0.1.minX) < ($1.1.midY, $1.1.minX) }.map(\.0)
        var order = standing.ids
        order.insert(contentsOf: put, at: standing.place(ofMiddle: union.midY))
        restack(Set(put), inLineOf: container, as: order)
    }

    /// Puts shapes at a place in a line, whatever they are and wherever they lie, in the order given: into the container, as
    /// `setContainer` puts them, then after the shape the spot names. What a program, a key and a move ask for by name, where what's let
    /// go goes by where it lies (`settle(_:)`). A read-only container, and a place that refuses them, take nothing: noted refused, and
    /// said (`.refused(by:)`), as `settle(_:)`'s is. A container that keeps no line takes them as `setContainer` does.
    @discardableResult
    public mutating func stand(_ ids: [ShapeID], at spot: LineSpot) -> Settlement {
        let before = refused
        setContainer(ids, to: spot.container)
        let refusing = refused.subtracting(before)
        guard refusing.isEmpty else { return .refused(by: refusing) }
        let kinds = registry.containingKinds, put = Set(ids)
        let there = Array(document.contents(of: spot.container, containingKinds: kinds).reversed()), held = Set(there)
        guard document[spot.container].flatMap({ registry.contentLine(of: $0) }) != nil else { return .settled(nudges: [:]) }
        // Those it took: after what stands before the spot that isn't one of them.
        let taken = ids.filter(held.contains)
        var order = there.filter { !put.contains($0) }
        let place = spot.after.flatMap(there.firstIndex(of:)).map { there[...$0].count { !put.contains($0) } } ?? 0
        order.insert(contentsOf: taken, at: place)
        restack(put, inLineOf: spot.container, as: order)
        return .settled(nudges: [:])
    }

    /// `stand(_:at:)` on a board of the file, its container there: as `settle(_:on:)` is `settle(_:)`.
    @discardableResult
    public mutating func stand(_ ids: [ShapeID], at spot: LineSpot, on board: BoardID) -> Settlement {
        guard board != self.board else { return stand(ids, at: spot) }
        guard var there = transaction(on: board) else { return .settled(nudges: [:]) }
        let settlement = there.stand(ids, at: spot)
        placedElsewhere.formUnion(there.changes.changed)
        take(there)
        return settlement
    }

    /// Moves shapes one place along the lines they stand in, toward the first or the last (`↑` and `↓` on what's selected in one):
    /// each past the next that isn't moving too, those at an end already staying. Read-only ones stay, refused. The ones that stand in a
    /// line, moved or not: the rest are the caller's.
    @discardableResult
    public mutating func stepInLine(_ ids: Set<ShapeID>, towardFirst: Bool) -> Set<ShapeID> {
        var lines: [ShapeID: Set<ShapeID>] = [:]
        do {
            let context = shapes
            for id in ids { if let holder = context.lineHolder(of: id) { lines[holder, default: []].insert(id) } }
        }
        for (holder, asked) in lines {
            // One that stays is one the rest pass, not one that goes with them.
            let moving = asked.filter { id in document[id].map { !refuses($0) } ?? false }
            var order = Array(document.contents(of: holder, containingKinds: registry.containingKinds).reversed())
            if !towardFirst { order.reverse() }
            for index in order.indices.dropFirst() where moving.contains(order[index]) && !moving.contains(order[index - 1]) {
                order.swapAt(index, index - 1)
            }
            restack(moving, inLineOf: holder, as: towardFirst ? order : order.reversed())
        }
        return lines.values.reduce(into: []) { $0.formUnion($1) }
    }

    /// Restacks `moved`, in `container`, so its contents are in `order`, first to last: nothing where they are.
    private mutating func restack(_ moved: Set<ShapeID>, inLineOf container: ShapeID, as order: [ShapeID]) {
        let kinds = registry.containingKinds
        guard document.contents(of: container, containingKinds: kinds).reversed().filter(Set(order).contains) != order else { return }
        for index in order.indices.reversed() where moved.contains(order[index]) {
            guard index + 1 < order.count else {
                sendToBack(order[index])
                continue
            }
            // Over the one after it, and what that holds.
            let next = order[index + 1]
            move(order[index], above: document.descendants(of: next, containingKinds: kinds).max { (document.index(of: $0) ?? 0) < (document.index(of: $1) ?? 0) } ?? next)
        }
    }
}

extension Transaction {
    /// Has the lines these shapes of `board` stand in stood up again as the step finishes, though it writes nothing of them.
    mutating func standLinesUp(holding ids: some Sequence<ShapeID>, on board: BoardID) {
        guard board == self.board else {
            guard var there = transaction(on: board) else { return }
            there.standLinesUp(holding: ids, on: board)
            return take(there)
        }
        for id in ids {
            guard let holder = document[id]?.container.flatMap({ document[$0] }), registry.contentLine(of: holder) != nil else { continue }
            unlined.insert(holder.id)
        }
    }
}

extension CanvasEditor {
    /// The place in a line right after these shapes, where they all stand in one; nil otherwise.
    func lineSpot(after shapes: [ShapeID]) -> LineSpot? {
        let context = shapeContext
        guard let first = shapes.first, let holder = context.lineHolder(of: first), shapes.allSatisfy({ context.lineHolder(of: $0) == holder }) else { return nil }
        return LineSpot(in: holder, after: context.line(in: holder)?.ids.last(where: Set(shapes).contains))
    }

    /// The place in a line that a point is at, where the innermost container it is in keeps one: after those whose middle it is below, as what's
    /// let go there goes. Nil anywhere else.
    func lineSpot(at point: CGPoint) -> LineSpot? {
        guard !registry.liningKinds.isEmpty, let site = ContainerRule.innermostFirst(containerSites(at: point)).first, site.isLine,
              let standing = shapeContext.line(in: site.id) else { return nil }
        let place = standing.place(ofMiddle: point.y)
        return LineSpot(in: site.id, after: place > 0 ? standing.ids[place - 1] : nil)
    }

    /// The lines these shapes of the board shown stand in, stood up again, in the step under way.
    func standLinesUp(holding ids: [ShapeID]) {
        guard ids.contains(where: { shapeContext.lineHolder(of: $0) != nil }) else { return }
        transact("Move") { $0.standLinesUp(holding: ids, on: board) }
    }

    /// How far up what is drawn over these shapes reaches may have changed (`registrar.roomOver`), told by who draws it once it knows: the
    /// step that made it so asked before it did. The lines they stand in are stood up again as that step closes, as for shapes laid out
    /// again; with no step open the next to touch the line finds it.
    public func roomOverDidChange(for ids: Set<ShapeID>) { restandLines(holding: ids) }

    /// Shapes were laid out again with nothing written of them (`shapesDidChangeLayout`): where a step's commit made them so (a type
    /// gained a field, so every note of it is taller), the lines they stand in, on any board, are stood up again as that step closes, in
    /// it. With no step open it is a view that changed (a fold), which writes nothing: the next step to touch the line finds it.
    func restandLines(holding ids: Set<ShapeID>) {
        guard !registry.liningKinds.isEmpty, undoHistory.openBoard != nil, !isFromOutside else { return }
        let file = storedFile
        let standing = ids.filter { id in
            guard let there = file.board(containing: id), let holder = file[there][id]?.container, let record = file[there][holder] else { return false }
            return registry.contentLine(of: record) != nil
        }
        guard !standing.isEmpty else { return }
        restanding.formUnion(standing)
        undoHistory.finishing(LinesStoodUp()) { [weak self] in
            guard let self else { return }
            let ids = restanding
            restanding = []
            let boards = Dictionary(grouping: ids) { storedFile.board(containing: $0) }
            transact(on: undoHistory.openBoard ?? board) { transaction in
                for (there, ids) in boards { if let there { transaction.standLinesUp(holding: ids, on: there) } }
            }
        }
    }
}

/// What a step whose commit laid shapes in lines out again finishes with (`UndoHistory.finishing`).
private struct LinesStoodUp: Hashable {}
