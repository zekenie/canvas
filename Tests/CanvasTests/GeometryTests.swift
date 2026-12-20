import CoreGraphics
import Geometry
import TestKit

@MainActor let geometryTests = Suite("Geometry", [
    test("an arc through three points") {
        let arc = try require(Arc(from: CGPoint(x: -1, y: 0), through: CGPoint(x: 0, y: 1), to: CGPoint(x: 1, y: 0)))
        expectClose(arc.center, .zero)
        expectClose(arc.radius, 1)
        expectClose(arc.point(at: 0.5), CGPoint(x: 0, y: 1))
    },
    test("collinear points make no arc") {
        expect(Arc(from: .zero, through: CGPoint(x: 1, y: 0), to: CGPoint(x: 2, y: 0)) == nil)
    },
    test("the camera keeps the anchor fixed when zooming") {
        var camera = Camera()
        let anchor = CGPoint(x: 300, y: 200), world = camera.toWorld(anchor)
        camera.setZoom(2.5, around: anchor)
        expectClose(camera.toView(world), anchor)
        camera.setZoom(100, around: anchor)
        expectEqual(camera.zoom, Camera.zoomRange.upperBound)
    },
    test("a camera fitting bounds centers them, with the inset shared by both sides, within zoomRange and maxZoom") {
        let view = CGSize(width: 1000, height: 700)
        let wide = Camera(fitting: CGRect(x: 0, y: 0, width: 2000, height: 600), in: view, inset: 100)
        expectClose(wide.zoom, 0.45)                                    // (1000 - 100) / 2000 across beats (700 - 100) / 600 down
        expectClose(wide.toView(CGPoint(x: 1000, y: 300)), CGPoint(x: 500, y: 350))
        expectClose(wide.toView(CGPoint(x: 0, y: 300)), CGPoint(x: 50, y: 350), within: 1e-9)
        let small = CGRect(x: 10, y: 10, width: 20, height: 20)
        expectEqual(Camera(fitting: small, in: view, inset: 100).zoom, Camera.zoomRange.upperBound)
        expectEqual(Camera(fitting: small, in: view, inset: 100, maxZoom: 1.2).zoom, 1.2)
        expectEqual(Camera(fitting: CGRect(x: 0, y: 0, width: 1_000_000, height: 10), in: view, inset: 100).zoom, Camera.zoomRange.lowerBound)
        let line = Camera(fitting: CGRect(x: 0, y: 50, width: 900, height: 0), in: view, inset: 100)
        expectClose(line.zoom, 1, within: 1e-9)                        // a flat side doesn't limit the zoom
        expectClose(line.toView(CGPoint(x: 450, y: 50)), CGPoint(x: 500, y: 350), within: 1e-9)
    },
    test("polygon containment and segment intersections") {
        let square = CGRect(x: 0, y: 0, width: 10, height: 10).polygon
        expect(polygonContains(square, CGPoint(x: 5, y: 5)))
        expect(!polygonContains(square, CGPoint(x: 15, y: 5)))
        expectEqual(intersections(ofSegmentFrom: CGPoint(x: -5, y: 5), to: CGPoint(x: 15, y: 5), withPolygon: square).count, 2)
    },
    test("containsStrictly is strict on every side") {
        let outer = CGRect(x: 0, y: 0, width: 10, height: 10)
        expect(outer.containsStrictly(CGRect(x: 1, y: 1, width: 8, height: 8)))
        expect(outer.containsStrictly(CGRect(x: 5, y: 5, width: 0, height: 0)))
        for inner in [CGRect(x: 0, y: 1, width: 8, height: 8), CGRect(x: 1, y: 0, width: 8, height: 8),
                      CGRect(x: 1, y: 1, width: 9, height: 8), CGRect(x: 1, y: 1, width: 8, height: 9), outer] {
            expect(!outer.containsStrictly(inner), "\(inner) shares an edge")
        }
    },
    test("touches includes shared edges and zero-width and zero-height rects") {
        let rect = CGRect(x: 0, y: 0, width: 10, height: 10)
        expect(rect.touches(CGRect(x: 10, y: 0, width: 5, height: 5)), "a shared edge")
        expect(!rect.intersects(CGRect(x: 10, y: 0, width: 5, height: 5)), "which intersects misses")
        expect(rect.touches(CGRect(x: 10, y: 10, width: 5, height: 5)), "a shared corner")
        expect(!rect.touches(CGRect(x: 10.5, y: 0, width: 5, height: 5)))
        expect(!rect.touches(CGRect(x: 0, y: -5.5, width: 5, height: 5)))
        let level = CGRect(x: -5, y: 5, width: 20, height: 0)
        expect(rect.touches(level) && level.touches(rect), "zero height")
        expect(rect.touches(CGRect(x: 5, y: -5, width: 0, height: 20)), "zero width")
        expect(!rect.touches(CGRect(x: 5, y: 11, width: 0, height: 20)))
    },
])

/// A curve that leaves (0, 0) going right and arrives at (300, 100) going right: an S, a level arrow's between two rows.
private let sCurve = Cubic(CGPoint(x: 0, y: 0), CGPoint(x: 150, y: 0), CGPoint(x: 150, y: 100), CGPoint(x: 300, y: 100))

/// Its points every `1 / count` of `t`, worked out by the polynomial written out, not by the type's own arithmetic.
private func sampled(_ cubic: Cubic, _ t: CGFloat) -> CGPoint {
    let (p0, p1, p2, p3) = (cubic.start, cubic.control1, cubic.control2, cubic.end)
    func axis(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
        pow(1 - t, 3) * a + 3 * pow(1 - t, 2) * t * b + 3 * (1 - t) * t * t * c + t * t * t * d
    }
    return CGPoint(x: axis(p0.x, p1.x, p2.x, p3.x), y: axis(p0.y, p1.y, p2.y, p3.y))
}

/// Its length summed over `count` chords of evenly spaced `t`: as near the true length as `count` is large.
private func chordLength(_ cubic: Cubic, count: Int) -> CGFloat {
    (1...count).reduce(0) { sum, index in
        sum + sampled(cubic, CGFloat(index - 1) / CGFloat(count)).distance(to: sampled(cubic, CGFloat(index) / CGFloat(count)))
    }
}

@MainActor let cubicTests = Suite("Cubic curves", [
    test("its points and tangents are the polynomial's, its ends where it starts and ends") {
        for step in 0...20 {
            let t = CGFloat(step) / 20
            expectClose(sCurve.point(at: t), sampled(sCurve, t), within: 1e-9)
        }
        expectEqual(sCurve.point(at: 0), sCurve.start)
        expectEqual(sCurve.point(at: 1), sCurve.end)
        expectClose(sCurve.tangent(at: 0), CGPoint(x: 1, y: 0), within: 1e-9)
        expectClose(sCurve.tangent(at: 1), CGPoint(x: 1, y: 0), within: 1e-9)
        expectClose(sCurve.point(at: 0.5), CGPoint(x: 150, y: 50), within: 1e-9)
        // A control on its end: the curve still sets off toward the next point.
        let pinned = Cubic(.zero, .zero, CGPoint(x: 0, y: 10), CGPoint(x: 10, y: 10))
        expectClose(pinned.tangent(at: 0), CGPoint(x: 0, y: 1), within: 1e-9)
        expectEqual(Cubic(.zero, .zero, .zero, .zero).tangent(at: 0.5), .zero)
    },
    test("split and trimmed are the same curve, reparameterized") {
        let (left, right) = sCurve.split(at: 0.3)
        expectClose(left.end, sCurve.point(at: 0.3), within: 1e-9)
        expectClose(right.start, sCurve.point(at: 0.3), within: 1e-9)
        for step in 0...10 {
            let u = CGFloat(step) / 10
            expectClose(left.point(at: u), sCurve.point(at: 0.3 * u), within: 1e-9)
            expectClose(right.point(at: u), sCurve.point(at: 0.3 + 0.7 * u), within: 1e-9)
        }
        let middle = sCurve.trimmed(from: 0.2, to: 0.7)
        for step in 0...10 {
            let u = CGFloat(step) / 10
            expectClose(middle.point(at: u), sCurve.point(at: 0.2 + 0.5 * u), within: 1e-9)
        }
        expectEqual(sCurve.trimmed(from: 0, to: 1), sCurve)
        expectEqual(sCurve.flattened(segments: 4).count, 5)
    },
    test("its length is the arc length, and a measure finds points by length both ways") {
        let truth = chordLength(sCurve, count: 20_000)
        expectClose(sCurve.length, truth, within: 0.05)
        let line = Cubic(.zero, CGPoint(x: 10, y: 0), CGPoint(x: 20, y: 0), CGPoint(x: 30, y: 0))
        expectClose(line.length, 30, within: 1e-9)
        let measure = sCurve.measured()
        expectClose(measure.length, sCurve.length, within: 1e-9)
        for fraction in [0.0, 0.1, 0.25, 0.5, 0.8, 1.0] as [CGFloat] {
            let t = measure.parameter(atLength: fraction * measure.length)
            expectClose(measure.length(at: t), fraction * measure.length, within: 0.01)
            // By length, not by t: a quarter of the length along is a quarter of the chords' sum along.
            expectClose(chordLength(sCurve.trimmed(from: 0, to: t), count: 4_000), fraction * truth, within: 0.1)
            expectClose(measure.fraction(nearest: measure.point(atFraction: fraction)), fraction, within: 0.001)
        }
        expectEqual(measure.parameter(atLength: -5), 0)
        expectEqual(measure.parameter(atLength: measure.length + 5), 1)
    },
    test("distance to it, bounds round it, and where it crosses a polygon") {
        expectClose(sCurve.distance(to: CGPoint(x: 150, y: 50)), 0, within: 0.01)
        expectClose(sCurve.distance(to: CGPoint(x: -10, y: 0)), 10, within: 1e-6)
        expectClose(sCurve.distance(to: CGPoint(x: 0, y: 30)), 30, within: 0.5)
        let bounds = sCurve.bounds
        expectClose(bounds.minX, 0, within: 1e-9)
        expectClose(bounds.maxX, 300, within: 1e-9)
        expectClose(bounds.minY, 0, within: 1e-9)
        expectClose(bounds.maxY, 100, within: 1e-9)
        // A curve that bows past its ends: its bounds hold the bow, not its controls.
        let bow = Cubic(.zero, CGPoint(x: 0, y: -100), CGPoint(x: 100, y: -100), CGPoint(x: 100, y: 0))
        expectClose(bow.bounds.minY, -75, within: 1e-6)
        expect(bow.bounds.minY > -100, "the controls aren't in its bounds")
        // A box round its middle: entered and left once each, where the polygon's sides are.
        let box = CGRect(x: 100, y: 20, width: 100, height: 60).polygon
        let crossings = sCurve.intersections(withPolygon: box)
        expectEqual(crossings.count, 2)
        for t in crossings {
            let point = sCurve.point(at: t)
            expect(abs(point.x - 100) < 1e-4 || abs(point.x - 200) < 1e-4 || abs(point.y - 20) < 1e-4 || abs(point.y - 80) < 1e-4,
                   "\(point) is on the box's edge")
        }
        expect(sCurve.intersections(withPolygon: CGRect(x: 400, y: 0, width: 10, height: 10).polygon).isEmpty)
    },
])

/// A path's pieces as cubics, read apart from how `cuttingOut(_:)` reads them, and as text, to a whole unit.
private func pieces(of path: CGPath) -> (cubics: [Cubic], text: String) {
    var cubics: [Cubic] = [], text: [String] = [], at = CGPoint.zero
    func said(_ points: [CGPoint]) -> String { points.map { "\(Int($0.x.rounded())),\(Int($0.y.rounded()))" }.joined(separator: " ") }
    path.applyWithBlock { element in
        let points = element.pointee.points
        switch element.pointee.type {
        case .moveToPoint:
            text.append("M" + said([points[0]]))
            at = points[0]
        case .addLineToPoint:
            text.append("L" + said([points[0]]))
            cubics.append(CubicChain.line(from: at, to: points[0]))
            at = points[0]
        case .addCurveToPoint:
            text.append("C" + said([points[0], points[1], points[2]]))
            cubics.append(Cubic(at, points[0], points[1], points[2]))
            at = points[2]
        default:
            text.append("?")
        }
    }
    return (cubics, text.joined(separator: " "))
}

@MainActor let openPathTests = Suite("A box cut out of a line", [
    test("every stretch outside the box is as it was, a last straight one too, and none runs back to the line's start") {
        // Out straight, round, and in straight: an arrow from a row back to a shape below it.
        let line = CubicChain([CubicChain.line(from: CGPoint(x: 400, y: 100), to: CGPoint(x: 80, y: 100)),
                               Cubic(CGPoint(x: 80, y: 100), CGPoint(x: 40, y: 100), CGPoint(x: 60, y: 460), CGPoint(x: 120, y: 460)),
                               CubicChain.line(from: CGPoint(x: 120, y: 460), to: CGPoint(x: 390, y: 460))]).cgPath
        func less(_ box: CGRect) -> String { pieces(of: line.cuttingOut(CGPath(roundedRect: box, cornerWidth: 4, cornerHeight: 4, transform: nil))).text }
        let first = "M400,100 L80,100", turn = "C40,100 60,460 120,460", last = "L390,460"
        expectEqual(less(CGRect(x: 130, y: 80, width: 235, height: 40)), "M400,100 L365,100 M130,100 L80,100 \(turn) \(last)", "a box on its first stretch")
        expectEqual(less(CGRect(x: 200, y: 440, width: 100, height: 40)), "\(first) \(turn) L200,460 M300,460 \(last)", "on its last")
        expectEqual(less(CGRect(x: 600, y: 80, width: 60, height: 40)), "\(first) \(turn) \(last)", "nowhere on it")
        expectEqual(less(CGRect(x: 380, y: 80, width: 60, height: 40)), "M380,100 L80,100 \(turn) \(last)", "over its start")
        expectEqual(less(CGRect(x: 370, y: 440, width: 60, height: 40)), "\(first) \(turn) L370,460", "over its end")
        expectEqual(less(CGRect(x: 0, y: 0, width: 500, height: 500)), "", "over all of it")
    },
    test("of lines of every kind, in one piece or two, with a box anywhere on them, it holds every point outside the box and none in it") {
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func next(_ range: ClosedRange<CGFloat>) -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return range.lowerBound + (range.upperBound - range.lowerBound) * CGFloat(seed >> 33) / CGFloat(1 << 31)
        }
        func point() -> CGPoint { CGPoint(x: next(-300...300).rounded(), y: next(-300...300).rounded()) }
        // A curve as 128 straight pieces, which are within 0.04 of it at the tightest turn here (64 are 0.16 off).
        func flat(_ cubics: [Cubic]) -> [[CGPoint]] { cubics.map { $0.flattened(segments: $0.isStraight ? 1 : 128) } }
        func distance(_ point: CGPoint, _ lines: [[CGPoint]]) -> CGFloat {
            var least = CGFloat.infinity
            for points in lines { for index in 1..<points.count { least = min(least, distanceToSegment(from: point, points[index - 1], points[index])) } }
            return least
        }
        for round in 0..<140 {
            // Straight; an arc; and a curve between two sides, straight for a stretch at neither end, the first, the last and both, the last of them
            // in two pieces (a key's line, cut inside its circle).
            let a = point(), b = point(), kind = round % 7
            let line: CGPath
            if kind == 1, let arc = Arc(from: a, through: (a + b) / 2 + CGPoint(x: next(20...90), y: next(20...90)), to: b) {
                let path = CGMutablePath()
                path.addArc(center: arc.center, radius: arc.radius, startAngle: arc.startAngle, endAngle: arc.startAngle + arc.sweep, clockwise: arc.sweep < 0)
                line = path
            } else {
                let out = CGPoint(x: next(0...1) < 0.5 ? -1 : 1, y: 0), back = CGPoint(x: next(0...1) < 0.5 ? -1 : 1, y: 0)
                let from = [3, 5, 6].contains(kind) ? a + out * next(20...200) : a, to = [4, 5, 6].contains(kind) ? b + back * next(40...200) : b
                let curve = Cubic(from, from + out * 70, to + back * 70, to)
                let chain = CubicChain(kind < 2 ? [CubicChain.line(from: a, to: b)]
                    : (from == a ? [] : [CubicChain.line(from: a, to: from)]) + [curve] + (to == b ? [] : [CubicChain.line(from: to, to: b)]))
                if kind == 6 {
                    let path = CGMutablePath(), measure = chain.measured()
                    path.addPath(chain.trimmed(from: 0, to: measure.parameter(atLength: measure.length - 30)).cgPath)
                    path.addPath(chain.trimmed(from: measure.parameter(atLength: measure.length - 20), to: 1).cgPath)
                    line = path
                } else {
                    line = chain.cgPath
                }
            }
            let whole = pieces(of: line).cubics
            // Over a point of it, an end's too; sometimes on none of it.
            let middle = round % 11 == 0 ? point() : whole[Int(next(0...0.999) * CGFloat(whole.count))].point(at: next(0...1))
            let box = CGRect(center: middle, size: CGSize(width: next(20...200), height: next(20...60)))
            let kept = pieces(of: line.cuttingOut(CGPath(rect: box, transform: nil))).cubics
            func along(_ cubics: [Cubic]) -> [CGPoint] { cubics.flatMap { cubic in (0...16).map { cubic.point(at: CGFloat($0) / 16) } } }
            let was = flat(whole), now = flat(kept)
            let lost = along(whole).filter { !box.insetBy(dx: -0.1, dy: -0.1).contains($0) && distance($0, now) > 0.1 }
            let stray = along(kept).filter { box.insetBy(dx: 0.1, dy: 0.1).contains($0) || distance($0, was) > 0.1 }
            expect(lost.isEmpty && stray.isEmpty, "line \(round), \(pieces(of: line).text), less \(box): lost \(lost.first.map(String.init(describing:)) ?? "nothing"), strayed to \(stray.first.map(String.init(describing:)) ?? "nowhere")")
        }
    },
])
