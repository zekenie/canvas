import Canvas
import CoreGraphics
import Geometry
import Neighbors
import Titles

/// What stands round something, in view points: what a highlight's words, and the room for its mark, keep clear of.
struct Surroundings {
    struct Thing {
        let shape: ShapeID
        let rect: CGRect
    }

    /// The cards. A region that holds shapes isn't one: words may stand on its floor.
    var cards: [Thing] = []
    /// The names over cards and regions.
    var names: [Thing] = []
    /// The words and pills in arrows' lines.
    var labels: [Thing] = []
    /// Arrows' lines, a point every few along them.
    var lines: [(shape: ShapeID, at: CGPoint)] = []
    /// What lies over the view's corners (the minimap) and at its edges.
    var covered: [CGRect] = []
    /// The part of the view that nothing covers.
    var view: CGRect = .zero

    /// Everything words would lie over, each with how far they keep from it and what a square point over it costs: what is pointed at (`own`)
    /// stands with them, so they may touch it.
    func taken(own: Set<ShapeID>) -> [(rect: CGRect, weight: CGFloat)] {
        cards.map { (own.contains($0.shape) ? $0.rect : $0.rect.insetBy(dx: -HighlightsStyle.clearOfShapes, dy: -HighlightsStyle.clearOfShapes), 1) }
            + (names + labels).map { ($0.rect.insetBy(dx: -HighlightsStyle.clearOfWords, dy: -HighlightsStyle.clearOfWords), HighlightsStyle.overWords) }
            + covered.map { ($0, HighlightsStyle.underCover) }
    }
}

extension [(rect: CGRect, weight: CGFloat)] {
    /// What a box over them costs: each square point it has in common with one, by its weight.
    func cost(of box: CGRect) -> CGFloat {
        reduce(0) { sum, thing in
            let common = thing.rect.intersection(box)
            return common.isNull ? sum : sum + common.width * common.height * thing.weight
        }
    }
}

extension CanvasEditor {
    /// What stands in a part of the view, in view points: O(what is there). With `lines`, arrows' lines too, a point every `lines` world units.
    /// As the view is now, or as it will be from `camera`, once it is there.
    func surroundings(in rect: CGRect, lines step: CGFloat? = nil, from camera: Camera? = nil) -> Surroundings {
        let clear = clearView, context = shapeContext, camera = camera ?? self.camera
        var found = Surroundings(covered: clear.covered + (pin?.mark.map { [$0.rect] } ?? []), view: clear.rect)
        // A name stands over its shape, as far as it is high.
        let reach = HighlightsStyle.nameReach / camera.zoom
        for record in paintOrder(in: camera.toWorld(rect).insetBy(dx: -reach, dy: -reach)) {
            guard let geometry = context.geometry(of: record.id), !geometry.isHidden, !geometry.bounds.isNull else { continue }
            guard geometry.isClosed else {
                if let label = geometry.label { found.labels.append(.init(shape: record.id, rect: camera.toView(label))) }
                if let step, let strokes = registry.strokes(of: record, in: context) {
                    let area = rect.insetBy(dx: -step, dy: -step)
                    found.lines += LineSamples(strokes.line, every: step).points.lazy.map { camera.toView($0) }.filter(area.contains).map { (record.id, $0) }
                }
                continue
            }
            let box = camera.toView(geometry.bounds), name = nameOver(record.id, geometry.bounds, atZoom: camera.zoom)
            if !registry.isContainer(record) { found.cards.append(.init(shape: record.id, rect: box)) }
            if name.height > 0 {
                found.names.append(.init(shape: record.id, rect: CGRect(x: box.minX, y: box.minY - name.height, width: name.width, height: name.height)))
            }
        }
        return found
    }
}

/// A line as points an even step apart, for what goes along it.
struct LineSamples {
    let points: [CGPoint]
    let length: CGFloat

    init(_ path: CGPath, every step: CGFloat) {
        let corners = Self.corners(of: path)
        var length: CGFloat = 0
        for (a, b) in zip(corners, corners.dropFirst()) { length += hypot(b.x - a.x, b.y - a.y) }
        self.length = length
        points = length > 0 ? PenLine.evenly(corners, count: max(Int((length / max(step, 0.1)).rounded(.up)), 2)).points : corners
    }

    /// A path's first line as straight pieces, short enough that none is told from the curve it is of.
    private static func corners(of path: CGPath) -> [CGPoint] {
        var points: [CGPoint] = [], isDone = false
        path.applyWithBlock { element in
            guard !isDone else { return }
            let to = element.pointee.points
            func curve(_ at: (CGFloat) -> CGPoint) { for i in 1...24 { points.append(at(CGFloat(i) / 24)) } }
            switch element.pointee.type {
            case .moveToPoint:
                if points.isEmpty { points.append(to[0]) } else { isDone = true }
            case .addLineToPoint:
                points.append(to[0])
            case .addQuadCurveToPoint:
                guard let from = points.last else { return }
                let (a, b) = (to[0], to[1])
                curve { t in
                    let s = 1 - t
                    return CGPoint(x: s * s * from.x + 2 * s * t * a.x + t * t * b.x, y: s * s * from.y + 2 * s * t * a.y + t * t * b.y)
                }
            case .addCurveToPoint:
                guard let from = points.last else { return }
                let (a, b, c) = (to[0], to[1], to[2])
                curve { t in
                    let s = 1 - t, p = s * s * s, q = 3 * s * s * t, r = 3 * s * t * t, u = t * t * t
                    return CGPoint(x: p * from.x + q * a.x + r * b.x + u * c.x, y: p * from.y + q * a.y + r * b.y + u * c.y)
                }
            case .closeSubpath:
                isDone = true
            @unknown default:
                break
            }
        }
        return points
    }

    /// The point `u` (0 to 1) of the way along, and which way the line goes there, radians.
    func along(_ u: CGFloat) -> (at: CGPoint, way: CGFloat) {
        guard points.count > 1 else { return (points.first ?? .zero, 0) }
        let last = points.count - 1, f = min(max(u, 0), 1) * CGFloat(last), i = min(Int(f), last - 1), p = f - CGFloat(i)
        let a = points[i], b = points[i + 1]
        return (CGPoint(x: mix(a.x, b.x, p), y: mix(a.y, b.y, p)), atan2(b.y - a.y, b.x - a.x))
    }
}
