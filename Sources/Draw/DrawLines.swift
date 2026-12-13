import Canvas
import CoreGraphics
import DrawScript
import Topology

// Which shapes a line runs over. A line is drawn straight to its ends and never routed round what lies between, so a run says,
// in one warning, the lines it drew (or put a shape on) that pass over a shape that isn't one of their ends; it bends nothing.

/// The shapes a connection's line runs over, over one board: the shapes with an inside, as `ObstacleIndex` files them.
@MainActor
struct LinesOverShapes {
    private let document: CanvasDocument
    private let shapes: ShapeContext
    private let registry: Registry
    private let line: DrawLinePoints
    private let ends: @MainActor (AnyShapeRecord, Registry) -> (from: ShapeID, to: ShapeID)?
    private let index: ObstacleIndex

    /// `kept` is a context that has the shapes worked out but for those `changed`: the board's as the run starts, for what a run leaves of it.
    init?(_ edging: DrawEdging?, document: CanvasDocument, shapes: ShapeContext, registry: Registry, kept: (shapes: ShapeContext, changed: Set<ShapeID>)? = nil) {
        guard let edging, let line = edging.line else { return nil }
        self.document = document
        self.shapes = shapes
        self.registry = registry
        self.line = line
        ends = edging.ends
        // No line is an obstacle, and working every one out costs what the board holds.
        let edges = edging.kind(registry), solid = document.shapes.filter { $0.kind != edges }
        var known: [ShapeID: CGRect] = [:]
        if let kept {
            for record in solid where !kept.changed.contains(record.id) { known[record.id] = kept.shapes.solidBounds(of: record.id) }
        }
        index = ObstacleIndex(solid, document: document, context: shapes, excluding: [], resized: known)
    }

    /// The shapes `connection`'s line runs over: none of its ends, a container of one, or a shape overlapping one.
    func over(_ connection: AnyShapeRecord) -> [AnyShapeRecord] {
        guard let (from, to) = ends(connection, registry) else { return [] }
        return over(line.points(connection, shapes), between: from, and: to)
    }

    /// The shapes of `ids` that some connection's line on the board runs over.
    func under(_ ids: Set<ShapeID>) -> Set<ShapeID> {
        let rects = ids.compactMap { shapes.solidBounds(of: $0) }
        var found: Set<ShapeID> = []
        for connection in document.shapes where !connection.isOpaque {
            if goesNear(rects, connection) { found.formUnion(over(connection).map(\.id).filter(ids.contains)) }
        }
        return found
    }

    /// Whether a connection may run over any of `rects`, asked before its line is worked out: its ends' boxes, grown by their longer side.
    func goesNear(_ rects: [CGRect], _ connection: AnyShapeRecord) -> Bool {
        guard let (from, to) = ends(connection, registry), let a = document[from]?.box, let b = document[to]?.box else { return false }
        let reach = max(a.union(b).width, a.union(b).height), near = a.union(b).insetBy(dx: -reach, dy: -reach)
        return rects.contains(where: near.intersects)
    }

    /// Whether a shape is on no other, but a container wholly round it.
    func isClear(_ id: ShapeID) -> Bool {
        guard let rect = shapes.solidBounds(of: id) else { return false }
        return !index.entries(in: rect).map { index.entries[$0] }.contains { $0.record.id != id && $0.rect.intersects(rect) && !($0.rect.contains(rect) && registry.isContainer($0.record)) }
    }

    private func over(_ points: [CGPoint], between from: ShapeID, and to: ShapeID) -> [AnyShapeRecord] {
        guard points.count > 1, from != to else { return [] }
        let area = points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
        let kinds = registry.containingKinds
        var apart: Set<ShapeID> = [from, to]
        for end in [from, to] { apart.formUnion(document.containers(of: end, containingKinds: kinds)) }
        let ours = [from, to].compactMap { shapes.solidBounds(of: $0)?.insetBy(dx: 1, dy: 1) }
        var found: [AnyShapeRecord] = []
        for position in index.entries(in: area.insetBy(dx: -1, dy: -1)) {
            let entry = index.entries[position]
            guard !apart.contains(entry.record.id), !ours.contains(where: { $0.intersects(entry.rect) }) else { continue }
            if zip(points, points.dropFirst()).contains(where: { Surroundings.crosses($0, $1, entry.rect) }) { found.append(entry.record) }
        }
        return found
    }
}

/// What a run asks the lines of once it is done: the arrows it drew or changed, the shapes it put somewhere (made, or moved by a
/// statement), and every shape it left somewhere else or at another size, which the arrows already there may now run over.
struct DrawLineCheck {
    var arrows: [ShapeID] = []
    var placed: Set<ShapeID> = []
    var touched: Set<ShapeID> = []
}

extension Drawing {
    /// The one warning for the lines that run over shapes: all that the arrows the run drew or changed run over, and of the other
    /// arrows, each over a shape it was not over before, or that the run put where it is (or an end of it), so a run that tries to
    /// clear a line hears whether it did, and one that has nothing to do with it hears nothing. Asked of `document` and `shapes` as
    /// the run leaves them: the transaction's, on a dry run, and the committed board's after a real one, which alone knows the places
    /// arrows take at a row or a side they share.
    func lineWarning(_ check: DrawLineCheck, document: CanvasDocument, shapes: ShapeContext) -> DrawWarning? {
        guard options.saysLines, let edging, let edgeKind, !check.arrows.isEmpty || !check.touched.isEmpty,
              let lines = LinesOverShapes(edging, document: document, shapes: shapes, registry: registry) else { return nil }
        var found: [(arrow: AnyShapeRecord, over: [AnyShapeRecord])] = []
        let own = Set(check.arrows)
        for id in check.arrows {
            if let arrow = document[id], !arrow.isOpaque, case let over = lines.over(arrow), !over.isEmpty { found.append((arrow, over)) }
        }
        if !check.touched.isEmpty {
            let rects = check.touched.compactMap { shapes.solidBounds(of: $0) }
            // The board before the run, read only where an arrow is found that the run may have had nothing to do with.
            var before: LinesOverShapes?
            for arrow in document.shapes where arrow.kind == edgeKind && !own.contains(arrow.id) && !arrow.isOpaque {
                guard let ends = edging.ends(arrow, registry), lines.goesNear(rects, arrow) else { continue }
                var over = lines.over(arrow)
                if !check.placed.contains(ends.from), !check.placed.contains(ends.to), over.contains(where: { !check.placed.contains($0.id) }),
                   let was = target.document[arrow.id] {
                    before = before ?? LinesOverShapes(edging, document: target.document, shapes: target.shapes, registry: registry)
                    let had = Set((before?.over(was) ?? []).map(\.id))
                    over.removeAll { !check.placed.contains($0.id) && had.contains($0.id) }
                }
                if !over.isEmpty { found.append((arrow, over)) }
            }
        }
        guard !found.isEmpty else { return nil }
        let said = found.prefix(DrawStyle.linesSaid).map { arrow, over in
            "\(arrowName(arrow, in: shapes)) over \(Self.list(over.map { lineName($0, in: shapes) }))"
        }
        let more = found.count - said.count
        let count = found.count
        // What those that go through a stand-in already can do is put it somewhere else.
        let through = found.compactMap { arrow, _ in edging.ends(arrow, registry).flatMap { ends in [ends.from, ends.to].first { stoodFor($0, in: shapes) != nil } } }
        let way = through.count == count ? through.first.flatMap { document[$0]?.kind }.map { "write a place on the edge for its \($0)" } : nil
        let text = "\(count) \(count == 1 ? "arrow runs" : "arrows run") over \(count == 1 ? "a shape that isn't its end" : "shapes that aren't their ends"): "
            + said.joined(separator: "; ") + (more > 0 ? "; and \(more) more" : "")
            + " — move a shape, write bend:, or \(way ?? "delete the edge and draw it via: reference")"
        return DrawWarning(line: nil, text)
    }

    /// An arrow by its ends as a script writes them, a reference as the shape it stands for: `"runs".agent_id -> "agents".id`.
    private func arrowName(_ arrow: AnyShapeRecord, in shapes: ShapeContext) -> String {
        guard let edging, let ends = edging.ends(arrow, registry) else { return "an arrow" }
        let rows = edging.parts(arrow, registry)
        func end(_ id: ShapeID, _ part: PartID?) -> String {
            guard let shape = stoodFor(id, in: shapes) ?? shapes.document[id] else { return "a shape" }
            let row = part.flatMap { part in registry.parts(of: shape)?.first { $0.id == part }?.name }
            return shapeName(shape, in: shapes) + (row.map(ShapeName.writtenRow) ?? "")
        }
        return "\(end(ends.from, rows.from)) -> \(end(ends.to, rows.to))"
    }

    /// A shape a line runs over: `"goals"`, or `the reference to "goals"`.
    private func lineName(_ shape: AnyShapeRecord, in shapes: ShapeContext) -> String {
        stoodFor(shape.id, in: shapes).map { "the \(shape.kind) to \(shapeName($0, in: shapes))" } ?? shapeName(shape, in: shapes)
    }

    private func shapeName(_ shape: AnyShapeRecord, in shapes: ShapeContext) -> String {
        brokenName(shape, on: shapes.document[shape.id] != nil ? target.board : editor.file.board(containing: shape.id) ?? target.board, shapes: shapes)
    }

    /// What a stand-in stands for, wherever it is in the file. Asked of the registry, as a script that joins nothing holds no stand-ins.
    private func stoodFor(_ id: ShapeID, in shapes: ShapeContext) -> AnyShapeRecord? {
        StandInRoute.read(id, in: shapes.document, registry.standIns).flatMap { shapes.document[$0.shape] ?? editor.file.record($0.shape) }
    }

    /// The first few names, then how many more: a long line on a dense board runs over dozens.
    private static func list(_ names: [String]) -> String {
        let more = names.count - DrawStyle.linesSaid
        let said = more > 0 ? names.prefix(DrawStyle.linesSaid) + ["\(more) more"] : names
        guard said.count > 1, let last = said.last else { return said.first ?? "" }
        return said.dropLast().joined(separator: ", ") + " and " + last
    }
}
