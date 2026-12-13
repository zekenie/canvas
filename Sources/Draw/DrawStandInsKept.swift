import Canvas
import CoreGraphics
import DrawScript
import Topology

// The stand-ins a board has already, as a run goes on around them. Nobody wrote where most of them are, and a script can't see what it
// clashes with, so one gives way where the script would be refused for it.

/// A stand-in on the board the run may put elsewhere, and the shape its arrows join it to, the first where there are several.
struct StandingStandIn {
    let record: AnyShapeRecord
    let near: ShapeID
}

extension Drawing {
    /// Places every shape the script moves (`place(without:)`), and where that can't be done for a stand-in in the way, again with the
    /// board's out of the way: each that something then lands on is landed again beside its own shape.
    mutating func place() throws(DrawError) {
        let before = self
        do {
            try place(without: [:])
        } catch {
            self = before
            let standing = standingStandIns()
            guard !standing.isEmpty else { throw error }
            do { try place(without: standing) } catch _ { throw error }
        }
    }

    /// The board's stand-ins for one shape that arrows join to others, but those the script deletes, names or places against, and those
    /// it may not change. None for a program's run, which says where its own go.
    private func standingStandIns() -> [ShapeID: StandingStandIn] {
        guard !measuring, !options.program, let edging, items.contains(where: \.moves) else { return [:] }
        let kinds = registry.standIns.kinds
        var found: [ShapeID: StandingStandIn] = [:]
        for record in target.document.shapes where kinds.contains(record.kind) && !deleted.contains(record.id) && itemByID[record.id] == nil && !target.isReadOnly(record) {
            if StandInRoute.read(record.id, in: target.document, registry.standIns) != nil { found[record.id] = StandingStandIn(record: record, near: record.id) }
        }
        guard !found.isEmpty else { return [:] }
        for case .shape(let record) in items.flatMap(\.targets).joined() { found[record.id] = nil }
        var joined: [ShapeID: [ShapeID]] = [:]
        for connection in connectionsNow() where !deleted.contains(connection.record.id) && edging.ends(connection.record, registry) != nil {
            for (pill, other) in [(connection.from, connection.to), (connection.to, connection.from)] where found[pill] != nil && other != pill {
                if joined[pill]?.contains(other) != true { joined[pill, default: []].append(other) }
            }
        }
        return found.compactMapValues { pill in
            joined[pill.record.id]?.first.map { StandingStandIn(record: pill.record, near: $0) }
        }
    }

    /// Once the script's shapes are placed, without the stand-ins of `standing` in their way: each a shape landed on is left to
    /// `landPills`, to land again beside its own.
    mutating func bringStandIns(_ standing: [ShapeID: StandingStandIn]) {
        guard !standing.isEmpty else { return }
        let carried = carriedShapes(), placed = items.filter { $0.free != nil && !registry.isContainer($0.record) }
        for record in target.document.shapes {
            // One in a container the run moves goes with it already.
            guard let pill = standing[record.id], carried[record.id] == nil, let rect = target.shapes.frame(of: record.id) else { continue }
            let kept = rect.insetBy(dx: -LayoutProblem.horizontalClearance, dy: -LayoutProblem.impliedListStep)
            if let on = placed.first(where: { $0.placed?.intersects(kept) == true }) { put(pill, on.statement) }
        }
    }

    /// Makes a stand-in of the board one of the run's shapes, left to `landPills`.
    private mutating func put(_ pill: StandingStandIn, _ statement: Statement) {
        guard let box = pill.record.box, let room = target.shapes.frame(of: pill.record.id),
              let stood = StandInRoute.read(pill.record.id, in: target.document, registry.standIns)?.shape else { return }
        var item = ShapeItem(statement: statement, shape: ShapeStatement(word: pill.record.kind.rawValue), kind: pill.record.kind, title: nil, existing: pill.record,
                             record: pill.record, size: box.size, room: room.size)
        item.roomOffset = CGPoint(x: room.minX - box.minX, y: room.minY - box.minY)
        item.implied = true
        item.landsWhereFree = true
        item.standsFor = (target.document[stood] ?? editor.file.record(stood)).map { named($0) } ?? "a shape"
        guard let connection = connectionsNow().first(where: { !deleted.contains($0.record.id) && ([$0.from, $0.to] == [pill.near, pill.record.id] || [$0.to, $0.from] == [pill.near, pill.record.id]) }) else { return }
        let isStart = connection.from == pill.near, parts = edging?.parts(connection.record, registry) ?? (from: nil, to: nil)
        item.joined = ShapeItem.Joined(near: pill.near, row: isStart ? parts.from : parts.to, level: (isStart ? parts.to : parts.from) != nil, far: stood,
                                       isStart: isStart, side: nil, isAsked: false)
        itemByID[pill.record.id] = items.count
        items.append(item)
    }
}
