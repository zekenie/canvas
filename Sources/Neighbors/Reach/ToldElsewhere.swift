import Canvas
import Topology

extension ToldReach {
    /// Some of what was found that a board doesn't show: what is on one other board.
    public struct Elsewhere: Sendable, Equatable {
        public let board: BoardID
        /// The nearest first, then as they come in the file.
        public let things: [ShapeID]
        /// Which ways they are.
        public let directions: Set<NeighborDirection>
    }

    /// What can't be seen from `board`, by the board it is on, the nearest board first: what isn't on it, is held by no card there, and has
    /// no reference there that is lit for it (one the arrows go into; where no subject is on the board, any for it, as `ReachState.light` has it).
    @concurrent
    nonisolated public func elsewhere(from board: BoardID, in file: CanvasFile, _ topology: TopologySnapshot?) async -> [Elsewhere] {
        let found = [(direction: NeighborDirection.downstream, found: down), (.upstream, up)]
        var seen = Set(found.flatMap { $0.found.shapes.keys }.filter { file.board(containing: $0) == board }.flatMap { topology?.forwards(of: $0) ?? [] })
        if let topology, !subjects.contains(where: { file.board(containing: $0.shape) == board }) {
            for (_, found) in found {
                let cameInAt = Set(found.rows.keys.map(\.shape))
                // One for a row is lit by that row, but where the arrows came to all of its shape.
                seen.formUnion(found.things.filter { id in
                    topology.standIns(for: id).contains { reference in
                        guard file.board(containing: reference) == board else { return false }
                        guard let row = topology.directPart(of: reference), cameInAt.contains(id) else { return true }
                        return found.rows[PartAddress(id, part: row)] != nil
                    }
                })
            }
        }
        var held: [BoardID: Bool] = [:], groups: [BoardID: [ShapeID: Int]] = [:], directions: [BoardID: Set<NeighborDirection>] = [:]
        for (direction, found) in found {
            for id in found.things where !seen.contains(id) {
                guard let on = file.board(containing: id), on != board else { continue }
                let isHeld = held[on] ?? (file.shape(on: board, holding: id) != nil)
                held[on] = isHeld
                guard !isHeld else { continue }
                groups[on, default: [:]][id] = min(groups[on]?[id] ?? .max, found.shapes[id] ?? .max)
                directions[on, default: []].insert(direction)
            }
        }
        // In the order they were found in, where they are as near.
        let place = Dictionary(found.flatMap(\.found.things).enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        func isBefore(_ a: (key: ShapeID, value: Int), _ b: (key: ShapeID, value: Int)) -> Bool { (a.value, place[a.key] ?? 0) < (b.value, place[b.key] ?? 0) }
        return groups.map { board, things in (board: board, things: things.sorted(by: isBefore)) }.sorted { isBefore($0.things[0], $1.things[0]) }
            .map { Elsewhere(board: $0.board, things: $0.things.map(\.key), directions: directions[$0.board] ?? []) }
    }
}
