import Canvas
import CoreGraphics
import DrawScript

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

    init?(_ edging: DrawEdging?, document: CanvasDocument, shapes: ShapeContext, registry: Registry) {
        guard let edging, let line = edging.line else { return nil }
        self.document = document
        self.shapes = shapes
        self.registry = registry
        self.line = line
        ends = edging.ends
        index = ObstacleIndex(Array(document.shapes), document: document, context: shapes, excluding: [], resized: [:])
    }

    /// The shapes `connection`'s line runs over: none of its ends, a container of one, or a shape overlapping one.
    func over(_ connection: AnyShapeRecord) -> [AnyShapeRecord] {
        guard let (from, to) = ends(connection, registry) else { return [] }
        return over(line.points(connection, shapes), between: from, and: to)
    }

    /// The shapes a straight line between the middles of two shapes would run over: for an edge not drawn yet.
    func over(from: ShapeID, to: ShapeID) -> [AnyShapeRecord] {
        guard let a = shapes.solidBounds(of: from), let b = shapes.solidBounds(of: to) else { return [] }
        return over([CGPoint(x: a.midX, y: a.midY), CGPoint(x: b.midX, y: b.midY)], between: from, and: to)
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

/// What a run asks the lines of once it is done: the arrows it drew or changed, and the shapes it made, moved or resized, which
/// the arrows already there may now run over.
struct DrawLineCheck {
    var arrows: [ShapeID] = []
    var touched: Set<ShapeID> = []
}

extension Drawing {
    /// The one warning for the lines that run over shapes: the arrows the run drew or changed, and any other arrow that now runs
    /// over a shape the run made, moved or resized. Asked of `document` and `shapes` as the run leaves them: the transaction's, on
    /// a dry run, and the committed board's after a real one, which knows how keys that share a row are fanned.
    func lineWarning(_ check: DrawLineCheck, document: CanvasDocument, shapes: ShapeContext) -> DrawWarning? {
        guard options.saysLines, let edgeKind, !check.arrows.isEmpty || !check.touched.isEmpty,
              let lines = LinesOverShapes(edging, document: document, shapes: shapes, registry: registry) else { return nil }
        var found: [(arrow: AnyShapeRecord, over: [AnyShapeRecord])] = []
        let own = Set(check.arrows)
        for id in check.arrows {
            if let arrow = document[id], !arrow.isOpaque, case let over = lines.over(arrow), !over.isEmpty { found.append((arrow, over)) }
        }
        if !check.touched.isEmpty {
            let rects = check.touched.compactMap { shapes.solidBounds(of: $0) }
            for arrow in document.shapes where arrow.kind == edgeKind && !own.contains(arrow.id) && !arrow.isOpaque {
                // Only an arrow that goes near what the run touched is worked out: its ends' boxes, grown by their longer side.
                guard let ends = edging?.ends(arrow, registry), let a = document[ends.from]?.box, let b = document[ends.to]?.box else { continue }
                let near = a.union(b).insetBy(dx: -max(a.union(b).width, a.union(b).height), dy: -max(a.union(b).width, a.union(b).height))
                guard rects.contains(where: near.intersects) else { continue }
                let over = lines.over(arrow).filter { check.touched.contains($0.id) }
                if !over.isEmpty { found.append((arrow, over)) }
            }
        }
        guard !found.isEmpty else { return nil }
        let board = target.board
        let said = found.prefix(DrawStyle.linesSaid).map { arrow, over in
            "\(arrowName(arrow, in: document, shapes: shapes)) over \(Self.list(over.map { brokenName($0, on: board, shapes: shapes) }))"
        }
        let more = found.count - said.count
        let count = found.count
        let text = "\(count) \(count == 1 ? "arrow runs" : "arrows run") over \(count == 1 ? "a shape that isn't its end" : "shapes that aren't their ends"): "
            + said.joined(separator: "; ") + (more > 0 ? "; and \(more) more" : "")
            + " — move a shape, or write bend: or via: reference"
        return DrawWarning(line: nil, text)
    }

    /// An arrow by its ends as a script writes them: `"runs".agent_id -> "agents".id`.
    private func arrowName(_ arrow: AnyShapeRecord, in document: CanvasDocument, shapes: ShapeContext) -> String {
        guard let edging, let ends = edging.ends(arrow, registry) else { return "an arrow" }
        let rows = edging.parts(arrow, registry)
        func end(_ id: ShapeID, _ part: PartID?) -> String {
            guard let shape = document[id] else { return "a shape" }
            let row = part.flatMap { part in registry.parts(of: shape)?.first { $0.id == part }?.name }
            return brokenName(shape, on: target.board, shapes: shapes) + (row.map(ShapeName.writtenRow) ?? "")
        }
        return "\(end(ends.from, rows.from)) -> \(end(ends.to, rows.to))"
    }

    private static func list(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }
}
