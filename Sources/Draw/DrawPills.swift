import Canvas
import CoreGraphics
import DrawScript
import Geometry
import Topology

// Where the stand-ins a run makes go, whose edges say nothing of where: worked out for every one beside a shape at once, when the
// run's shapes are placed, so no arrow of the shape runs through another's pill. One that its edge places, or names a side for, is
// placed by the layout, as a shape statement's is, and is in the way of these.

/// The board a run lands its stand-ins on, read once for what the run leaves out of it, however many it lands.
@MainActor
final class LandingBoard {
    private var read: (gone: Set<ShapeID>, surroundings: Surroundings)?

    func surroundings(on board: BoardID, moving size: CGSize, without gone: Set<ShapeID>, in editor: CanvasEditor) -> Surroundings? {
        if let read, read.gone == gone { return read.surroundings.moving(size) }
        let surroundings = Surroundings(on: board, moving: size, carrying: Array(gone), in: editor)
        read = surroundings.map { (gone, $0) }
        return surroundings
    }
}

extension Drawing {
    /// The stand-ins the layout leaves to `landPills`: those beside a shape that one of the run's reaches from a row. Beside a shape
    /// reached only as a whole, the layout lists them at its side (`StandInRoute.spot`), and they are landed again only where an
    /// arrow or a label has no room there.
    func leftToLand() -> Set<Int> {
        let joined = items.indices.filter { items[$0].joined != nil && items[$0].exact == nil }
        let fromRows = Set(joined.compactMap { items[$0].joined.flatMap { $0.row == nil ? nil : $0.near } })
        return Set(joined.filter { items[$0].joined.map { fromRows.contains($0.near) } ?? false })
    }

    /// Lands the stand-ins of the run whose edges say nothing of where, shape by shape.
    ///
    /// Those beside one shape are a column (`Surroundings.landing(ofColumn:beside:)`): on the side the shapes they stand for are, where
    /// those are on this board (a column on each side where they are on both), joining the one an earlier run left there. One alone
    /// is a column of one, so a run an edge comes to what one run of them all does. Each for a line between rows (a key) lands
    /// where its line is clean, level with its row first, as an editor's pick lands one (`Surroundings.landing(of:joinedFrom:of:)`).
    /// Either way in the frame the shape is in where they fit there, else wholly outside it, which is said.
    mutating func landPills() {
        var beside: [ShapeID: [Int]] = [:], order: [ShapeID] = []
        for index in items.indices where items[index].exact == nil {
            guard let joined = items[index].joined else { continue }
            if beside[joined.near] == nil { order.append(joined.near) }
            beside[joined.near, default: []].append(index)
        }
        guard !order.isEmpty else { return }
        // The shapes of the board that are not where they were, or not at all: where they go is the run's to say.
        var gone = deleted
        for item in items { if let existing = item.existing, item.placed != target.shapes.frame(of: existing.id) { gone.insert(existing.id) } }
        let straight = straightLines()
        for near in order {
            guard let indices = beside[near], let start = pillStart(near) else { continue }
            let sided = indices.filter { [.above, .below].contains(items[$0].joined?.side) }
            for index in sided { landAlone(index, start, straight: straight, excluding: gone) }
            let keys = indices.filter { items[$0].joined?.level == true && items[$0].joined?.row != nil && items[$0].joined?.side == nil }
            let others = indices.filter { !keys.contains($0) && !sided.contains($0) }
            for index in keys { landAlone(index, start, straight: straight, excluding: gone) }
            guard !others.isEmpty else { continue }
            if others.allSatisfy({ items[$0].placed != nil }), stands(others, start) { continue }
            let standing = standingPills(beside: near, start, excluding: gone)
            landColumns(others, start, standing: standing, straight: straight, excluding: gone)
            sayOutside(others, start, standing: standing, excluding: gone)
        }
    }

    /// The shape pills go beside, as the run leaves it: its box, its rows, and the frame it is in.
    private struct PillStart {
        let id: ShapeID
        let bounds: CGRect
        let rows: PartFrames
        var frame: (record: AnyShapeRecord, rect: CGRect, mayEnter: Bool)?
    }

    private func pillStart(_ id: ShapeID) -> PillStart? {
        var bounds: CGRect, rows: PartFrames
        func alone(_ record: AnyShapeRecord) -> ShapeGeometry? {
            target.shapes.layingOut(with: [record], removing: deleted).over(CanvasDocument(shapes: [record])).geometry(of: id)
        }
        if let index = itemByID[id] ?? items.firstIndex(where: { $0.record.id == id }) {
            guard let placed = items[index].placed else { return nil }
            var record = withoutRowsDeleted(items[index].record)
            record.box = boxWritten(of: items[index])
            (bounds, rows) = (placed, alone(record)?.parts ?? PartFrames())
        } else {
            // One the run only deletes rows of, with the rows it leaves.
            let left = rowDeletes.contains { $0.shape == id } ? target.document[id].map { withoutRowsDeleted($0) } : nil
            guard let geometry = left.map(alone) ?? target.shapes.geometry(of: id) else { return nil }
            (bounds, rows) = (geometry.bounds, geometry.parts)
        }
        guard !bounds.isNull, bounds.isFinite else { return nil }
        var start = PillStart(id: id, bounds: bounds, rows: rows)
        if let holder = containerOfEnd(id, item: items.firstIndex { $0.record.id == id }),
           let record = items.first(where: { $0.record.id == holder })?.record ?? target.document[holder],
           let rect = items.first(where: { $0.record.id == holder })?.placed ?? target.shapes.geometry(of: holder)?.bounds, rect.contains(bounds) {
            start.frame = (record, rect, !target.isReadOnly(record))
        }
        return start
    }

    /// The box a shape is written with where the layout places it.
    func boxWritten(of item: ShapeItem) -> CGRect? {
        item.placed.map { CGRect(origin: CGPoint(x: $0.minX - item.roomOffset.x, y: $0.minY - item.roomOffset.y), size: item.size) }
    }

    /// The board around a stand-in of `size`, as the run leaves it, and the boxes the run puts there.
    private func around(_ size: CGSize, _ start: PillStart, but indices: [Int], excluding gone: Set<ShapeID>) -> (surroundings: Surroundings, avoiding: [CGRect])? {
        guard let surroundings = landingBoard.surroundings(on: target.board, moving: size, without: gone, in: editor) else { return nil }
        let avoiding = items.indices.filter { index in
            !indices.contains(index) && items[index].record.id != start.id && (items[index].existing.map { gone.contains($0.id) } ?? true)
        }.compactMap { items[$0].placed }
        return (surroundings, avoiding)
    }

    private mutating func landed(_ index: Int, _ rect: CGRect, above: [ShapeID]) {
        items[index].placed = rect
        items[index].zones = above
        items[index].landsWhereFree = true
    }

    /// One pill, an endpoint's, in the frame its shape is in, where its line from its row is clean.
    private mutating func landInFrame(_ index: Int, _ start: PillStart, excluding gone: Set<ShapeID>) -> Bool {
        let size = items[index].room
        guard let frame = start.frame, frame.mayEnter, let joined = items[index].joined, let row = joined.row.flatMap({ start.rows.frame($0)?.rect }),
              let (surroundings, avoiding) = around(size, start, but: [index], excluding: gone),
              let found = surroundings.landing(of: size, joinedFrom: row, of: start.id, bounds: start.bounds, avoiding: avoiding, inView: false,
                                               within: frame.rect.insetBy(dx: PlacingStyle.columnInset, dy: PlacingStyle.columnInset),
                                               sides: sides(facing: facing(index, start)), reach: pill(index, start).reach) else { return false }
        landed(index, found.rect, above: found.above)
        return true
    }

    /// One pill by itself: where its line from its row is clean; nowhere so, beside the shape, past what is in its way.
    private mutating func landAlone(_ index: Int, _ start: PillStart, straight: [StraightLine], excluding gone: Set<ShapeID>) {
        let size = items[index].room
        guard let (surroundings, avoiding) = around(size, start, but: [index], excluding: gone), let joined = items[index].joined else { return }
        if joined.side == nil, let row = joined.row.flatMap({ start.rows.frame($0)?.rect }) {
            let reach = joined.level ? PlacingStyle.pillReach : pill(index, start).reach
            let facing = facing(index, start)
            let sides = joined.level && facing == nil ? nil : self.sides(facing: facing)
            // A pill an endpoint reaches stays in its frame where it fits; a key's, whose table is in a database, goes level with it.
            if !joined.level, landInFrame(index, start, excluding: gone) { return }
            // Its line leaves the row's side level before it turns, so one down past the edge of another pill of the shape runs over that.
            let beside = joined.level ? [] : items.filter { $0.joined?.near == start.id && $0.record.id != items[index].record.id }.compactMap(\.placed)
                .map { $0.insetBy(dx: -LayoutProblem.horizontalClearance, dy: 0) }
            // In the view where a spot there is clean, and never worse for where the window is scrolled; one nobody asked for, under no
            // line where there is such a spot.
            let around = joined.isAsked ? nil : linesAround(start, straight: straight, excluding: gone)
            for (lines, inView) in (around.map { [$0.lines + $0.others, []] } ?? [[]]).flatMap({ [($0, true), ($0, false)] }) {
                // A card's several lines are worth more than its being in the view: level first, wherever the window is.
                if inView, size != items[index].size { continue }
                guard let found = surroundings.landing(of: size, joinedFrom: row, of: start.id, bounds: start.bounds, avoiding: avoiding, under: lines, level: joined.level,
                                                       labels: beside, inView: inView, sides: sides, reach: reach),
                      start.frame.map({ $0.mayEnter || !$0.rect.intersects(found.rect) }) ?? true else { continue }
                return landed(index, found.rect, above: found.above)
            }
        }
        if isCardUnasked(index) {
            foldCard(index)
            return items[index].joined == nil ? () : landAlone(index, start, straight: straight, excluding: gone)
        }
        let sides: [Direction] = joined.side.map { [$0] } ?? (joined.isStart ? [.right, .left, .below, .above] : [.left, .right, .below, .above])
        guard let found = surroundings.near(start.bounds, avoiding: avoiding + [start.bounds], sides: sides)
        else { return landed(index, CGRect(origin: CGPoint(x: start.bounds.maxX + PlacingStyle.pillReach, y: start.bounds.midY - size.height / 2), size: size), above: []) }
        landed(index, found.rect, above: found.above)
    }

    /// A pill as a column takes it: the arrows the run joins it to the shape it is beside by, each with the label it will carry.
    private func pill(_ index: Int, _ start: PillStart) -> ColumnPill {
        let pill = items[index].record, through = edgesThrough[pill.id] ?? []
        let arrows = through.compactMap { place -> ColumnPill.Arrow? in
            let edge = edges[place], atStart = edge.standIn?.place == .to
            guard (atStart ? edge.from : edge.to) == start.id else { return nil }
            let row = (atStart ? edge.fromPart : edge.toPart).flatMap { start.rows.frame($0)?.rect }
            return ColumnPill.Arrow(from: row ?? start.bounds, isRow: row != nil, label: labelSize(of: edge, pill: pill, start: start.id))
        } + (items[index].existing == nil ? [] : connectionsNow().filter { !deleted.contains($0.record.id) }.compactMap { arrow($0, at: pill.id, start) })
        let sideTop = items[index].room == items[index].size ? nil : items[index].size.height / 2 - items[index].roomOffset.y
        return ColumnPill(size: items[index].room, arrows: arrows, sideTop: sideTop, isShared: through.contains { ![nil, .own].contains(edges[$0].edge.share) })
    }

    /// Whether a stand-in of the board, at `rect`, stands far enough off its shape for the labels of the arrows it has now.
    func reachesItsLabels(_ index: Int, at rect: CGRect) -> Bool {
        guard let near = items[index].joined?.near, let start = pillStart(near) else { return true }
        let gap = max(rect.minX - start.bounds.maxX, start.bounds.minX - rect.maxX)
        return gap <= 0 || gap >= pill(index, start).reach - PlacingStyle.leastLabelRoom
    }

    /// How large the label is that an arrow of the run will carry, its words on one line: as the arrow is laid out between two shapes
    /// far apart, or `room` apart, where a longer one wraps. Nil for one with none.
    private func labelSize(of edge: EdgeItem, pill: AnyShapeRecord, start: ShapeID, room: CGFloat = 4000) -> CGSize? {
        guard let arrow = edge.provisional else { return nil }
        // The pill again stands in for the shape it starts at, whose rows say nothing of the label.
        var near = pill.copy(as: start), far = pill
        near.box?.origin = .zero
        far.box?.origin = CGPoint(x: (pill.box?.width ?? 0) + room, y: 0)
        let records = [near, far, arrow]
        return target.shapes.layingOut(with: records).over(CanvasDocument(shapes: records)).geometry(of: arrow.id)?.label?.size
    }

    /// The side of `start` its edge names, or the shape a pill stands for is on; nil where it is on another board, or above or below.
    private func facing(_ index: Int, _ start: PillStart) -> Direction? {
        if let side = items[index].joined?.side { return side }
        guard let far = items[index].joined?.far, let rect = items.first(where: { $0.record.id == far })?.placed ?? target.shapes.geometry(of: far)?.bounds else { return nil }
        return rect.minX >= start.bounds.maxX ? .right : rect.maxX <= start.bounds.minX ? .left : nil
    }

    private func sides(facing side: Direction?) -> [Direction] { side == .left ? [.left, .right] : [.right, .left] }

    /// An arrow the board has between the shape and a pill, as a column takes it; nil for one between others.
    private func arrow(_ connection: BoardConnection, at pill: ShapeID, _ start: PillStart) -> ColumnPill.Arrow? {
        let atStart = connection.from == start.id
        guard (atStart ? connection.to : connection.from) == pill, (atStart ? connection.from : connection.to) == start.id else { return nil }
        let parts = edging?.parts(connection.record, registry) ?? (from: nil, to: nil)
        let row = (atStart ? parts.from : parts.to).flatMap { start.rows.frame($0)?.rect }
        return ColumnPill.Arrow(from: row ?? start.bounds, isRow: row != nil, label: target.shapes.geometry(of: connection.record.id)?.label?.size)
    }

    /// The pills the board has that arrows join to `near`, with the rows those leave: what a column is joined by.
    private func standingPills(beside near: ShapeID, _ start: PillStart, excluding gone: Set<ShapeID>) -> [(rect: CGRect, pill: ColumnPill)] {
        guard target.document[near] != nil, !gone.contains(near) else { return [] }
        var found: [ShapeID: (rect: CGRect, pill: ColumnPill)] = [:], order: [ShapeID] = []
        for connection in connectionsNow() where (connection.from == near || connection.to == near) && !deleted.contains(connection.record.id) {
            let other = connection.from == near ? connection.to : connection.from
            guard !gone.contains(other), let rect = target.shapes.geometry(of: other)?.bounds, rect.isFinite, !rect.isNull,
                  StandInRoute.read(other, in: target.document, standIns) != nil, let arrow = arrow(connection, at: other, start) else { continue }
            if found[other] == nil { order.append(other) }
            found[other, default: (rect, ColumnPill(size: rect.size, arrows: []))].pill.arrows.append(arrow)
        }
        return order.compactMap { found[$0] }
    }

    /// The lines of the arrows the run leaves near `start`, and of those it draws straight from it, with their labels: what the pills'
    /// own keep clear of where there is a choice.
    private func linesAround(_ start: PillStart, straight: [StraightLine], excluding gone: Set<ShapeID>) -> (lines: [[CGPoint]], others: [[CGPoint]], labels: [CGRect]) {
        var lines: [[CGPoint]] = [], labels: [CGRect] = []
        let reach = PlacingStyle.pillReach * CGFloat(PlacingStyle.pillSteps + 2)
        let region = start.bounds.insetBy(dx: -reach, dy: -reach)
        let moved = gone.union(gatheredLines)
        for connection in connectionsNow() where !deleted.contains(connection.record.id) && ![connection.from, connection.to, connection.record.id].contains(where: moved.contains) {
            guard let geometry = target.shapes.geometry(of: connection.record.id), !geometry.isHidden, geometry.bounds.intersects(region) else { continue }
            lines.append(geometry.outline)
            if let label = geometry.label { labels.append(label) }
        }
        for edge in edges where edge.standIn == nil && edge.gathers == nil && edge.from != edge.to && (edge.from == start.id || edge.to == start.id) && !isDrawnThrough(edge) {
            let atStart = edge.from == start.id, other = atStart ? edge.to : edge.from
            guard let far = items.first(where: { $0.record.id == other })?.placed ?? target.shapes.geometry(of: other)?.bounds, !deleted.contains(other) else { continue }
            let row = (atStart ? edge.fromPart : edge.toPart).flatMap { start.rows.frame($0)?.rect } ?? start.bounds
            let goesRight = far.midX >= start.bounds.midX
            lines.append(Surroundings.level(from: CGPoint(x: goesRight ? start.bounds.maxX : start.bounds.minX, y: row.midY),
                                            to: CGPoint(x: goesRight ? max(far.minX, start.bounds.maxX) : min(far.maxX, start.bounds.minX), y: far.midY)))
        }
        let loops = ownLines(start)
        lines += loops.lines
        labels += loops.labels
        // A stand-in the run put there itself is under none of the run's other straight lines, though its own line may cross them.
        guard items.contains(where: { $0.joined?.near == start.id && $0.joined?.isAsked == false }) else { return (lines, [], labels) }
        return (lines, straight.filter { $0.from != start.id && $0.to != start.id && $0.box.intersects(region) }.map(\.points), labels)
    }

    /// The lines of the arrows the run draws from a row of `start` to another of its own, as they'll run, with their labels.
    private func ownLines(_ start: PillStart) -> (lines: [[CGPoint]], labels: [CGRect]) {
        let arrows = edges.compactMap { $0.from == start.id && $0.to == start.id ? $0.provisional : nil }.filter { target.document[$0.id] == nil }
        guard !arrows.isEmpty, var record = items.first(where: { $0.record.id == start.id })?.record ?? target.document[start.id] else { return ([], []) }
        if let item = items.first(where: { $0.record.id == start.id }) { record.box = boxWritten(of: item) ?? record.box }
        let records = [record] + arrows, shapes = target.shapes.layingOut(with: records, removing: deleted).over(CanvasDocument(shapes: records))
        let drawn = arrows.compactMap { shapes.geometry(of: $0.id) }.filter { !$0.isHidden }
        return (drawn.map(\.outline), drawn.compactMap(\.label))
    }

    /// Whether a shape stands right or left of rows of another, level with them, with none of that one's own calls on that side.
    func isLevel(_ far: ShapeID, with rows: [PartID], of near: ShapeID) -> Bool {
        guard let start = pillStart(near), let rect = box(of: far) else { return false }
        let middles = rows.compactMap { start.rows.frame($0)?.rect.midY }
        guard let top = middles.min(), let bottom = middles.max(), (rect.minY...rect.maxY).contains((top + bottom) / 2) else { return false }
        let isRight = rect.minX >= start.bounds.maxX
        guard isRight || rect.maxX <= start.bounds.minX else { return false }
        let drawn = connectionsNow().filter { $0.from == near && $0.to == near && !deleted.contains($0.record.id) }.compactMap { target.shapes.geometry(of: $0.record.id)?.outline }
        return !(ownLines(start).lines + drawn).joined().contains { isRight ? $0.x > start.bounds.maxX + 1 : $0.x < start.bounds.minX - 1 }
    }

    /// Whether the board has an edge through a stand-in already, so it runs straight to neither of the shapes it names.
    private func isDrawnThrough(_ edge: EdgeItem) -> Bool {
        edgeMatches(from: edge.from, to: edge.to, bothHeads: edge.edge.bothHeads, among: connectionsNow().filter { !deleted.contains($0.record.id) }, in: target.document)
            .contains { $0.standIn != nil || gatheredLines.contains($0.connection.record.id) }
    }

    /// The line of an edge the run draws straight, and the box round its ends.
    private struct StraightLine {
        let from: ShapeID
        let to: ShapeID
        let box: CGRect
        let points: [CGPoint]
    }

    /// The lines of the edges the run draws straight, for stand-ins it puts there itself: none where it puts none.
    private func straightLines() -> [StraightLine] {
        guard items.contains(where: { $0.joined?.isAsked == false }) else { return [] }
        return edges.compactMap { edge in
            guard edge.standIn == nil, edge.gathers == nil, edge.from != edge.to, !isDrawnThrough(edge), let a = pillStart(edge.from), let b = pillStart(edge.to) else { return nil }
            let from = a.bounds, to = b.bounds, goesRight = to.midX >= from.midX
            func middle(_ end: PillStart, _ part: PartID?) -> CGFloat { (part.flatMap { end.rows.frame($0)?.rect } ?? end.bounds).midY }
            return StraightLine(from: edge.from, to: edge.to, box: from.union(to),
                                points: Surroundings.level(from: CGPoint(x: goesRight ? from.maxX : from.minX, y: middle(a, edge.fromPart)),
                                                           to: CGPoint(x: goesRight ? max(to.minX, from.maxX) : min(to.maxX, from.minX), y: middle(b, edge.toPart))))
        }
    }

    /// Whether the pills the layout listed beside a shape joined as a whole stand where their arrows read clean: each arrow's label is
    /// on one line, and neither it nor the arrow is on another pill or label.
    private func stands(_ indices: [Int], _ start: PillStart) -> Bool {
        let rects = indices.compactMap { items[$0].placed }
        var labels: [CGRect] = []
        for index in indices {
            guard let rect = items[index].placed else { return false }
            let side: Direction
            if rect.minX >= start.bounds.maxX { side = .right } else if rect.maxX <= start.bounds.minX { side = .left } else { return false }
            let pill = pill(index, start), paths = Surroundings.paths(of: pill, from: start.bounds, to: rect, side)
            if paths.contains(where: { path in rects.contains { $0 != rect && Surroundings.touches(path, $0) } }) { return false }
            let room = side == .right ? rect.minX - start.bounds.maxX : start.bounds.minX - rect.maxX
            for edge in (edgesThrough[items[index].record.id] ?? []).map({ edges[$0] }) {
                let record = items[index].record
                if let label = labelSize(of: edge, pill: record, start: start.id), label.width <= PlacingStyle.widestLabel,
                   let there = labelSize(of: edge, pill: record, start: start.id, room: room), there.height > label.height + 0.5 { return false }
            }
            for label in pill.labels(along: paths, side) {
                if labels.contains(where: label.intersects) { return false }
                labels.append(label)
            }
        }
        return true
    }

    /// A column on each side the pills' shapes are on; those whose shapes are on neither go with the column there, else the larger,
    /// but one that several rows' arrows run into goes where they cross the fewest others.
    private mutating func landColumns(_ indices: [Int], _ start: PillStart, standing: [(rect: CGRect, pill: ColumnPill)], straight: [StraightLine],
                                      excluding gone: Set<ShapeID>) {
        var left = indices.filter { facing($0, start) == .left }, right = indices.filter { facing($0, start) == .right }
        let neither = indices.filter { facing($0, start) == nil }
        if !neither.isEmpty {
            let there = (left: standing.filter { $0.rect.maxX <= start.bounds.minX }.count, right: standing.filter { $0.rect.minX >= start.bounds.maxX }.count)
            let goesLeft = there.left != there.right ? there.left > there.right
                : left.count != right.count ? left.count > right.count : neither.allSatisfy { items[$0].joined?.isStart == false }
            var sides = (left: standing.filter { $0.rect.maxX <= start.bounds.minX }.map(\.pill) + left.map { pill($0, start) },
                         right: standing.filter { $0.rect.minX >= start.bounds.maxX }.map(\.pill) + right.map { pill($0, start) })
            // Each of its own calls beside the shape is in the way of every line out on that side.
            let loops = ownLines(start).lines.map { $0.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) } }
            let calls = (left: loops.filter { $0.minX < start.bounds.minX - 1 }.count, right: loops.filter { $0.maxX > start.bounds.maxX + 1 }.count)
            for index in neither {
                let pill = pill(index, start)
                let crossed = (left: sides.left.map(pill.crossings).reduce(calls.left, +), right: sides.right.map(pill.crossings).reduce(calls.right, +))
                if crossed.left != crossed.right ? crossed.left < crossed.right : goesLeft {
                    left.append(index)
                    sides.left.append(pill)
                } else {
                    right.append(index)
                    sides.right.append(pill)
                }
            }
            (left, right) = (left.sorted(), right.sorted())
        }
        let around = linesAround(start, straight: straight, excluding: gone)
        // One column a side, where both end on one.
        var standing = standing
        for (sided, side) in [(right, Direction.right), (left, .left)] where !sided.isEmpty {
            var column = sided, pills = column.map { pill($0, start) }
            guard let (surroundings, taken) = self.around(pills[0].size, start, but: indices.filter { !items[$0].landsWhereFree }, excluding: gone) else { continue }
            var avoiding = taken
            let isNamed = column.contains { items[$0].joined?.side != nil }
            func landing(shifted: CGFloat = 0) -> ColumnLanding? {
                surroundings.landing(ofColumn: pills, beside: start.id, bounds: start.bounds, sides: isNamed ? [side] : sides(facing: side), frame: start.frame?.rect,
                                     mayEnter: start.frame?.mayEnter ?? true, standing: standing, avoiding: avoiding, lines: around.lines, under: around.others,
                                     labels: around.labels, shifted: shifted)
            }
            var best = landing()
            // A card nobody asked for gives way to its name where there is no room for it: the one with the fewest arrows first, until
            // the column lands, and lands in the frame its shape is in if it can.
            let isOut = { (found: ColumnLanding?) in found == nil || found?.isInside == false && start.frame?.mayEnter == true }
            if isOut(best) {
                let wide = (items: items, column: column, pills: pills, best: best, unfolded: unfolded, standing: standing, avoiding: avoiding)
                while isOut(best), let place = column.indices.filter({ isCardUnasked(column[$0]) }).min(by: { pills[$0].arrows.count < pills[$1].arrows.count }) {
                    let index = column[place]
                    foldCard(index)
                    if items[index].joined == nil, let rect = items[index].placed {
                        // One of the board's is back where it stood, and the others go with it.
                        column.remove(at: place)
                        standing.append((rect, pill(index, start)))
                        avoiding.append(rect)
                    }
                    pills = column.map { pill($0, start) }
                    if column.isEmpty { break }
                    best = landing()
                }
                if column.isEmpty { continue }
                if isOut(best), wide.best != nil { (items, column, pills, best, unfolded, standing, avoiding) = wide }
            }
            // The run's own choice, which the shape's straight lines run over wherever it is level: a place or two above or below.
            if column.allSatisfy({ items[$0].joined?.isAsked == false }), best?.cost != 0 {
                let place = (pills.map(\.size.height).max() ?? 0) + LayoutProblem.impliedListStep
                for shift in [-1, 1, -2, 2] {
                    if let found = landing(shifted: CGFloat(shift) * place), found.cost < best?.cost ?? .max { best = found }
                }
            }
            // Put on the side the others are to go on: those after it in its column, or all in one column where that is better.
            if side == .right, !left.isEmpty, !isNamed, left.allSatisfy({ items[$0].joined?.side == nil }), let found = best, found.rects.allSatisfy({ $0.maxX <= start.bounds.minX }) {
                func landing(_ indices: [Int], beside there: [(rect: CGRect, pill: ColumnPill)]) -> ColumnLanding? {
                    let landing = surroundings.landing(ofColumn: indices.map { pill($0, start) }, beside: start.id, bounds: start.bounds, sides: [.left], frame: start.frame?.rect,
                                                       mayEnter: start.frame?.mayEnter ?? true, standing: there, avoiding: avoiding, lines: around.lines, under: around.others,
                                                       labels: around.labels)
                    return landing?.isInside == found.isInside ? landing : nil
                }
                var after = landing(left, beside: standing + zip(found.rects, pills).map { (rect: $0, pill: $1) })
                if let rects = after?.rects, rects.contains(where: { rect in found.rects.contains { $0.intersects(rect) } }) { after = nil }
                let both = (column + left).sorted(), together = landing(both, beside: standing)
                if let together, together.cost < found.cost + (after?.cost ?? 1000) {
                    for (place, index) in both.enumerated() { landed(index, together.rects[place], above: together.above[place]) }
                    return
                }
                if let after {
                    for (place, index) in column.enumerated() { landed(index, found.rects[place], above: found.above[place]) }
                    for (place, index) in left.enumerated() { landed(index, after.rects[place], above: after.above[place]) }
                    return
                }
            }
            if let found = best {
                // One with no room beside the shape in its frame may have it below, where its edge names no side.
                if !found.isInside, !isNamed, column.count == 1, landInFrame(column[0], start, excluding: gone) { continue }
                for (place, index) in column.enumerated() { landed(index, found.rects[place], above: found.above[place]) }
                standing += zip(found.rects, pills).map { (rect: $0, pill: $1) }
            } else {
                for index in column { landAlone(index, start, straight: straight, excluding: gone) }
            }
        }
    }

    /// Says once of a shape in a frame that its pills are outside it, with the size that would hold them. They are drawn, and no run
    /// moves one unasked, so it's their edges drawn anew that go in the larger frame.
    private mutating func sayOutside(_ indices: [Int], _ start: PillStart, standing: [(rect: CGRect, pill: ColumnPill)], excluding gone: Set<ShapeID>) {
        guard let frame = start.frame, frame.mayEnter else { return }
        let outside = indices.filter { items[$0].joined?.isAsked == true && items[$0].placed.map { !frame.rect.contains($0) } ?? false }
        guard let first = outside.first else { return }
        let name = named(frame.record)
        let near = items.first { $0.record.id == start.id }.map(subject(of:)) ?? target.document[start.id].map { named($0) } ?? "it"
        let one = outside.count == 1, what = one ? subject(of: items[first]) : "the \(outside.count) \(items[first].kind)s from \(near)"
        var hint = ""
        // As they would land in it, grown right and down to hold them.
        let pills = outside.map { pill($0, start) }
        let wide = CGRect(x: frame.rect.minX, y: frame.rect.minY, width: frame.rect.width + 10_000, height: frame.rect.height + 10_000)
        if let (surroundings, avoiding) = around(pills[0].size, start, but: indices, excluding: gone.union([frame.record.id])),
           let found = surroundings.landing(ofColumn: pills, beside: start.id, bounds: start.bounds, sides: [.right], frame: wide, standing: standing,
                                            avoiding: avoiding.filter { $0 != frame.rect }), found.isInside {
            let held = found.rects.reduce(frame.rect) { $0.union($1.insetBy(dx: -PlacingStyle.columnInset, dy: -PlacingStyle.columnInset)) }
            let size = { (length: CGFloat) in Int((length / 10).rounded(.up)) * 10 }
            hint = " — \(frame.record.kind) \(name) \(LanguageKey.size.rawValue): \(size(held.width))x\(size(held.height)), and \(one ? "its edge" : "their edges") deleted and drawn again, makes it"
        }
        notes.append(DrawWarning(line: items[first].statement.line,
                                 "\(what) \(one ? "is" : "are") outside \(name), which has no room for \(one ? "it" : "them") beside \(near)\(hint)"))
    }
}
