import Canvas
import CoreGraphics
import DrawScript

// Shapes a script puts in a container that keeps its contents in a line (`ShapeContaining.contentLine`: an inbox). The line says where
// they go, not their placements: those with none stand first, together, in the order they are written; `below "X"` and `above "X"`, X
// in the line, stand there. So nothing is refused for room, and a statement placed below or above something in a line is in it too,
// `in` or no. The lines are laid out once every shape's room is known (`Drawing.layOut()`), the containers made as big as that, and each
// shape is held at its slot in its container as the rest is placed (`LineSlot.pin`), so what is placed against one is placed against
// where it ends up. The commit stands them there (`Drawing.standUp(in:)`), and the step's own lining up has the last word.

/// Where a shape a script draws stands in a line.
struct LineSlot {
    let holder: ShapeID
    /// What it comes after, on the board or drawn; nil for the first.
    let after: ShapeID?
    /// Its room, from the container's top left.
    let frame: CGRect

    /// What holds its box there, `container` where it's laid out: against the corner of its slot, as `inside "F" top-left` is F's.
    func pin(to container: LayoutProblem.Ref) -> LayoutProblem.ResolvedClause {
        let corner = LayoutProblem.ResolvedTarget(container, part: .topLeft, partRect: CGRect(origin: frame.origin, size: .zero), written: "")
        return LayoutProblem.ResolvedClause(relation: .inside, targets: [corner], gap: .units(0), written: "")
    }
}

extension Drawing {
    /// What a statement puts its shape by in a line: the shape its placement names, and which side of it.
    private struct LineNeighbor {
        let id: ShapeID
        let isBelow: Bool
        /// The line that shape stands in as the run leaves it.
        let holder: ShapeID
    }

    /// Lays out the lines the script changes: a slot for each shape it puts in one, and the containers as big as that makes them.
    mutating func layOutLines(reading context: ShapeContext) {
        guard registry.containingKinds.contains(where: { registry.contentLine(of: $0) != nil }) else { return }
        let lines = linesJoined()
        for (index, holder) in lines { fit(index, toLineIn: holder, reading: context) }
        // What each line it touches holds already, less what the script deletes or puts anywhere.
        let gone = deletedShapes.union(items.compactMap { $0.moves ? $0.existing?.id : nil })
        var touched = Set(lines.values)
        for item in items where registry.contentLine(of: item.kind) != nil { touched.insert(item.record.id) }
        touched.formUnion(deletedShapes.union(items.compactMap { $0.existing?.id }).compactMap(target.shapes.lineHolder(of:)))
        var order: [ShapeID: [ShapeID]] = [:]
        for holder in touched.subtracting(deletedShapes) { order[holder] = (target.shapes.line(in: holder)?.ids ?? []).filter { !gone.contains($0) } }
        put(lines, in: &order)
        // The innermost first: one in another's line stands there as big as its own makes it.
        for holder in order.keys.sorted(by: { (lineDepth($0), $0.description) > (lineDepth($1), $1.description) }) {
            layOutLine(order[holder]!, in: holder, reading: context)
        }
    }

    /// Has a shape that comes into a line from anywhere else be the size its kind is in one (`FitsLines`), as the step would once it's drawn,
    /// so that is what the line is laid out by; one whose statement writes its `size:` is that size.
    private mutating func fit(_ index: Int, toLineIn holder: ShapeID, reading context: ShapeContext) {
        let item = items[index]
        guard item.shape.size == nil, let line = lineRecord(holder).flatMap({ registry.contentLine(of: $0) }),
              item.existing.map({ target.shapes.lineHolder(of: $0.id) != holder }) ?? true else { return }
        let fitted = registry.fitted(item.record, to: line)
        guard fitted != item.record, let size = fitted.box?.size else { return }
        (items[index].record, items[index].size) = (fitted, size)
        // Over what the context keeps of it, which is as it was.
        giveRoom(index, reading: context.layingOut(with: [withoutRowsDeleted(fitted)]))
    }

    /// The line each shape the statements put in one goes in, by its place in `items`: the one `in` names, or, where it names nothing,
    /// the one that what it's placed below or above stands in.
    private func linesJoined() -> [Int: ShapeID] {
        var lines: [Int: ShapeID] = [:]
        let placed = items.indices.filter { items[$0].moves && items[$0].exact == nil && !items[$0].implied }
        for index in placed { if let named = items[index].holder, !registry.isRegion(named) { lines[index] = named.id } }
        // As far as a chain of them goes, on whichever lines it's written.
        while true {
            let more = placed.filter { lines[$0] == nil && items[$0].holder == nil && neighbor(of: $0, lines) != nil }
            guard !more.isEmpty else { return lines }
            for index in more { lines[index] = neighbor(of: index, lines)?.holder }
        }
    }

    /// The first thing standing in a line that a statement places its shape below or above, in `line` if that's given.
    private func neighbor(of index: Int, _ lines: [Int: ShapeID], in line: ShapeID? = nil) -> LineNeighbor? {
        for (clause, found) in zip(items[index].shape.clauses, items[index].targets) {
            guard case .direction(let way) = clause.relation, way == .below || way == .above, found.count == 1 else { continue }
            let id: ShapeID, holder: ShapeID?
            switch found[0] {
            case .item(let other):
                id = items[other].record.id
                holder = items[other].moves ? lines[other] : target.shapes.lineHolder(of: id)
            case .shape(let record):
                id = record.id
                holder = target.shapes.lineHolder(of: id)
            case .board, .view, .origin: continue
            }
            // Never its own line, or that of something it holds: it can't stand in itself.
            if let holder, line == nil || line == holder, !holds(items[index].record.id, holder) { return LineNeighbor(id: id, isBelow: way == .below, holder: holder) }
        }
        return nil
    }

    /// Whether `line` is `shape`, or in it at any depth, as the run leaves them.
    private func holds(_ shape: ShapeID, _ line: ShapeID) -> Bool {
        var next: ShapeID? = line, seen: Set<ShapeID> = []
        while let at = next, seen.insert(at).inserted {
            if at == shape { return true }
            next = items.first { $0.record.id == at }?.holder?.id ?? target.shapes.container(of: at)
        }
        return false
    }

    /// Puts what the statements put in each line among what it holds, as they are written: those that name nothing in it first,
    /// together; those below or above one there by it, once it stands. What is put by one of a run is of that run, so the next of the run
    /// comes after it.
    private mutating func put(_ lines: [Int: ShapeID], in order: inout [ShapeID: [ShapeID]]) {
        var waiting = lines.keys.sorted()
        // What each one put is in the run of: the shape it's below, or `.some(nil)`, the run that is first in the line.
        var runs: [ShapeID: ShapeID?] = [:]
        /// How many of a line are in a run, or in one in it.
        func length(of run: ShapeID?, in line: [ShapeID]) -> Int {
            line.count { id in
                var next = id
                while let up = runs[next] {
                    if up == run { return true }
                    guard let up else { return false }
                    next = up
                }
                return false
            }
        }
        while !waiting.isEmpty {
            func stands(_ index: Int) -> Bool {
                neighbor(of: index, lines, in: lines[index]).map { order[$0.holder]?.contains($0.id) == true } ?? true
            }
            // Of those placed by each other in a round, one goes first.
            let index = waiting.remove(at: waiting.firstIndex(where: stands) ?? 0), id = items[index].record.id, holder = lines[index]!
            let clauses = items[index].landsWhereFree ? 0 : items[index].shape.clauses.count
            if let by = neighbor(of: index, lines, in: holder), let at = order[holder]?.firstIndex(of: by.id) {
                let place = by.isBelow ? at + 1 + length(of: by.id, in: order[holder] ?? []) : at
                order[holder]?.insert(id, at: place)
                // Above one of a run, it's in that run; above one that stood there, in none.
                if by.isBelow { runs[id] = .some(by.id) } else if let run = runs[by.id] { runs[id] = .some(run) }
                if clauses > 1 { noteLine(index, in: holder) }
            } else {
                let place = length(of: nil, in: order[holder] ?? [])
                order[holder]?.insert(id, at: place)
                runs[id] = .some(nil)
                if clauses > 0 { noteLine(index, in: holder) }
            }
        }
    }

    /// A placement that says something a line doesn't go by is said.
    private mutating func noteLine(_ index: Int, in holder: ShapeID) {
        guard let record = lineRecord(holder) else { return }
        notes.append(DrawWarning(line: items[index].statement.line,
                                 "\(named(record)) keeps what it holds in a line, so \(subject(of: items[index])) stands in that: "
                                     + "below or above something in it is all that says where"))
    }

    /// Stands `ids`, first to last, in a container's line: the slots of those the script puts there, where the rest move to as they make
    /// way (`lined`), and how big that makes the container.
    private mutating func layOutLine(_ ids: [ShapeID], in holder: ShapeID, reading context: ShapeContext) {
        guard let record = lineRecord(holder) else { return }
        let byID = Dictionary(items.indices.map { (items[$0].record.id, $0) }, uniquingKeysWith: { first, _ in first })
        let stood = ids.map { id -> ContentLine.Item in
            var record = byID[id].map { items[$0].record } ?? target.document[id]
            let size = byID[id].map { items[$0].room } ?? lined[id]?.size ?? target.shapes.frame(of: id)?.size ?? .zero
            record?.box?.size = size
            return ContentLine.Item(size: size, over: record.map { registry.roomOver($0, in: context) } ?? 0)
        }
        guard let (frames, size) = registry.laidOut(stood, inLineOf: record.kind) else { return }
        if let index = byID[holder] {
            if items[index].shape.size != nil, items[index].size != size {
                notes.append(DrawWarning(line: items[index].statement.line, "\(subject(of: items[index])) is as big as the line it holds, so its size: is left out"))
            }
            (items[index].size, items[index].room) = (size, size)
        }
        // Where it stays, what it holds is where it will be; one that moves takes them along.
        let origin = byID[holder].map { items[$0].moves } == true ? nil : target.shapes.frame(of: holder)?.origin
        if let origin { lined[holder] = CGRect(origin: origin, size: size) }
        for (place, id) in ids.enumerated() {
            if let index = byID[id], items[index].moves {
                items[index].slot = LineSlot(holder: holder, after: place == 0 ? nil : ids[place - 1], frame: frames[place])
                items[index].landsWhereFree = true
            } else if let origin {
                lined[id] = frames[place].offsetBy(dx: origin.x, dy: origin.y)
            }
        }
    }

    /// A container the script draws, as it draws it, or one on the board.
    private func lineRecord(_ id: ShapeID) -> AnyShapeRecord? { items.first { $0.record.id == id }?.record ?? target.document[id] }

    /// How deep in others a container is, once the run is done.
    private func lineDepth(_ id: ShapeID) -> Int {
        items.first { $0.record.id == id && $0.existing == nil }.map { holders(of: $0).count }
            ?? target.document.containers(of: id, containingKinds: registry.containingKinds).count
    }

    // MARK: Committing

    /// Stands each shape with a slot in its line, first to last, so what one comes after is there by then. One its container refuses is
    /// the run's refusal, said as settling's is.
    func standUp(in transaction: inout Transaction) throws(DrawError) {
        for item in items.filter({ $0.slot != nil }).sorted(by: { $0.slot!.frame.minY < $1.slot!.frame.minY }) {
            let slot = item.slot!, said = transaction.refusalNotes.count
            if case .refused(let refusing) = transaction.stand([item.record.id], at: LineSpot(in: slot.holder, after: slot.after)) {
                throw refusal(of: item, by: refusing, settling: [item.record.id], since: said, in: transaction)
            }
        }
    }
}
