import AppKit

/// A path's subpaths with the dashes each is stroked in: a quiet, even dash that stands the same size on screen at every zoom. A
/// closed subpath's dash is stretched a little so a whole number of dashes goes round it and none is cut short where it starts; an
/// open one is dashed as it is.
enum DashedStroke {
    /// One subpath, and the dash lengths (on, off) it is stroked with, in the path's own units.
    struct Piece {
        let path: CGPath
        let lengths: [CGFloat]
    }

    /// The pieces of `paths`, each subpath of a closed path (`closed`) or of an open one (a line) apart. `on` and `off` are in the
    /// path's units.
    static func pieces(of paths: [CGPath], closed: Bool, on: CGFloat, off: CGFloat) -> [Piece] {
        var pieces: [Piece] = []
        for path in paths {
            var current = CGMutablePath()
            var start = CGPoint.zero, last = CGPoint.zero, length: CGFloat = 0, started = false
            func finish(closing: Bool) {
                guard started else { return }
                var total = length
                if closing {
                    total += hypot(start.x - last.x, start.y - last.y)
                    current.closeSubpath()
                }
                pieces.append(Piece(path: current, lengths: lengths(for: total, closed: closing || closed, on: on, off: off)))
                current = CGMutablePath()
                length = 0
                started = false
            }
            path.applyWithBlock { pointer in
                let element = pointer.pointee
                let points = element.points
                switch element.type {
                case .moveToPoint:
                    finish(closing: false)
                    current.move(to: points[0])
                    start = points[0]; last = points[0]; started = true
                case .addLineToPoint:
                    current.addLine(to: points[0])
                    length += hypot(points[0].x - last.x, points[0].y - last.y)
                    last = points[0]
                case .addQuadCurveToPoint:
                    current.addQuadCurve(to: points[1], control: points[0])
                    length += flattened(from: last, steps: 8) { t in
                        let u = 1 - t
                        return CGPoint(x: u * u * last.x + 2 * u * t * points[0].x + t * t * points[1].x,
                                       y: u * u * last.y + 2 * u * t * points[0].y + t * t * points[1].y)
                    }
                    last = points[1]
                case .addCurveToPoint:
                    current.addCurve(to: points[2], control1: points[0], control2: points[1])
                    length += flattened(from: last, steps: 12) { t in
                        let u = 1 - t
                        let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                        return CGPoint(x: a * last.x + b * points[0].x + c * points[1].x + d * points[2].x,
                                       y: a * last.y + b * points[0].y + c * points[1].y + d * points[2].y)
                    }
                    last = points[2]
                case .closeSubpath:
                    finish(closing: true)
                @unknown default:
                    break
                }
            }
            finish(closing: false)
        }
        return pieces
    }

    /// The length of a curve walked in `steps` straight pieces from `origin`.
    private static func flattened(from origin: CGPoint, steps: Int, at point: (CGFloat) -> CGPoint) -> CGFloat {
        var previous = origin, total: CGFloat = 0
        for step in 1...steps {
            let next = point(CGFloat(step) / CGFloat(steps))
            total += hypot(next.x - previous.x, next.y - previous.y)
            previous = next
        }
        return total
    }

    private static func lengths(for total: CGFloat, closed: Bool, on: CGFloat, off: CGFloat) -> [CGFloat] {
        guard closed, total > 0 else { return [on, off] }
        let scale = total / (max(1, (total / (on + off)).rounded()) * (on + off))
        return [on * scale, off * scale]
    }
}
