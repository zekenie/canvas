import Canvas
import DrawScript
import Topology

// Several rows of one shape that each have an arrow to one other shape, near it: the arrows, not the distance, are what makes the two
// not really connectable (`Drawing.goesThroughStandIn`), and they go through a card beside the shape they come from. Counted here,
// the run's and the board's, and the board's lines among them sent through the card with the run's.

extension Drawing {
    /// The arrows from rows of one shape to another as a whole.
    struct RowArrows {
        /// How many there are, straight and through a stand-in, but for those somebody bent or aimed: 0 where they are to stay lines.
        var count = 0
        /// Those of the board that run straight, as draw draws them: no bend, no aim of anybody's.
        var lines: [AnyShapeRecord] = []
        /// The rows they leave.
        var rows: [PartID] = []
    }

    /// The arrows from rows of each shape the run draws one from, by the two shapes: the board's and those the run adds (`isNew`).
    mutating func rowArrows(_ isNew: (EdgeItem) -> Bool) -> [EdgeEnds: RowArrows] {
        guard let standIns, let line = edging?.line else { return [:] }
        var found: [EdgeEnds: RowArrows] = [:], through: [EdgeEnds: Int] = [:]
        _ = boardConnections()
        for edge in edges where edge.fromPart != nil && edge.toPart == nil && edge.from != edge.to && !edge.edge.bothHeads && !edge.edge.isStraight {
            guard edge.standIn != nil || isNew(edge) && addressedMatches(from: edge.from, to: edge.to, bothHeads: false, among: connections(at: [edge.from, edge.to]).filter { !deleted.contains($0.record.id) }, in: target.document, identity: edge.identity,
                                                                         apart: edge.apart, parts: (edge.fromPart, nil)).isEmpty else { continue }
            let pair = EdgeEnds(from: edge.from, to: edge.to)
            found[pair, default: RowArrows()].count += 1
            found[pair]?.rows += [edge.fromPart].compactMap { $0 }
        }
        guard !found.isEmpty else { return [:] }
        // A line the run says is to be one (`via: none`, `bend:`) stays.
        let kept = Set(edges.filter { $0.standIn == nil && !isNew($0) }.flatMap { edge in
            addressedMatches(from: edge.from, to: edge.to, bothHeads: edge.edge.bothHeads, among: connections(at: [edge.from, edge.to]).filter { !deleted.contains($0.record.id) }, in: target.document, identity: edge.identity, apart: edge.apart,
                             parts: (edge.fromPart, edge.toPart)).map(\.connection.record.id)
        })
        for connection in boardConnections() where !deleted.contains(connection.record.id) {
            let far = target.document[connection.to].flatMap(standIns.directTarget), pair = EdgeEnds(from: connection.from, to: far ?? connection.to)
            guard found[pair] != nil, let parts = edging?.parts(connection.record, registry), let row = parts.from, parts.to == nil else { continue }
            if far == nil {
                guard line.isUnaimed(connection.record, registry), !kept.contains(connection.record.id), !target.isReadOnly(connection.record) else { continue }
                found[pair]?.lines.append(connection.record)
            } else {
                through[pair, default: 0] += 1
            }
            found[pair]?.count += 1
            found[pair]?.rows.append(row)
        }
        for (pair, arrows) in found where !arrows.lines.isEmpty {
            // As many as crowd ran straight before the run, or ran beside the others' card: somebody left them so.
            if arrows.lines.count >= PlacingStyle.crowded { found[pair] = RowArrows() } else if through[pair, default: 0] > 1 { found[pair]?.lines = [] }
        }
        // What is level beside its rows already is where a card would put it: the lines are as clear as they would be into that.
        for (pair, arrows) in found where arrows.count >= PlacingStyle.crowded && isLevel(pair.to, with: arrows.rows, of: pair.from) { found[pair] = RowArrows() }
        return found
    }

    /// Sends the board's straight `lines` from the shape `edge` starts at through the stand-in it was sent through, with it.
    mutating func gather(_ lines: [AnyShapeRecord], with edge: EdgeItem) -> [Int] {
        guard let standIn = edge.standIn else { return [] }
        return lines.map { line in
            let row = edging?.parts(line, registry).from
            var written = edge.edge
            written.fromRow = rowName(row, at: edge.from, in: target.document)
            written.attributes = []
            var item = EdgeItem(statement: edge.statement, edge: written, fromPart: row, from: edge.from, to: edge.to, fromName: edge.fromName, toName: edge.toName,
                                attributes: [:], settings: [:], given: [], identity: nil, apart: nil)
            item.gathers = line
            item.standIn = NewStandIn(id: standIn.id, place: standIn.place, kind: standIn.kind, shared: true)
            item.isCrowded = true
            edges.append(item)
            edgesThrough[standIn.id, default: []].append(edges.count - 1)
            return edges.count - 1
        }
    }

    /// A line of the board as the run has it, its end on the stand-in `edge` goes through; nil where it can't end there.
    func gathered(_ line: AnyShapeRecord, through edge: EdgeItem, in document: CanvasDocument, shapes: ShapeContext) -> AnyShapeRecord? {
        guard let edging, edge.standIn != nil else { return nil }
        let ends = edge.bound
        return try? edging.make(EdgeRequest(from: ends.from, to: ends.to, fromPart: edge.fromPart, fromName: edge.fromName.said, toName: edge.toName.said, written: edge.edge.written,
                                            toStandsFor: standsFor(ends.to, in: document), beside: []), line, shapes)
    }

    /// The lines of the board the run sends through a stand-in, by id.
    var gatheredLines: Set<ShapeID> { Set(edges.compactMap { $0.standIn == nil ? nil : $0.gathers?.id }) }
}
