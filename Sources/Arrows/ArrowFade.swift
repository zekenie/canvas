import AppKit
import Canvas
import Geometry

// Close up, every arrow is exact, and a board with thousands of them sends dozens across a view that shows neither what they start at
// nor what they end at. While many of the arrows in view lead out of it, those are drawn at full strength where they end in it and
// less the further they go, and one that only crosses it isn't drawn: what is left is what the shapes in view have to say. Few
// arrows are left as they are, and the effect comes in by degrees, as the count and an arrow's ends move, so nothing pops.
//
// tldraw draws every arrow in full at every zoom.

/// How the arrows that lead out of the view are thinned: from the view and how many they are.
struct ArrowCrowd: Equatable {
    /// The part of the board in view, world units.
    let view: CGRect
    /// 0 for a few, drawn as ever; 1 for a crowd.
    let thinning: CGFloat

    /// No crowd, wherever.
    static let none = ArrowCrowd(view: .infinite, thinning: 0)

    /// How much `count` arrows leading out of the view are thinned.
    static func thinning(of count: CGFloat) -> CGFloat {
        min(max((count - ArrowStyle.crowdFrom) / (ArrowStyle.crowdFull - ArrowStyle.crowdFrom), 0), 1)
    }

    private var longerSide: CGFloat { max(view.width, view.height) }

    /// How much an end is in view: 1 inside it, and less the further out it is, 0 from `ArrowStyle.crowdEdge` of the view on.
    func presence(of end: CGPoint) -> CGFloat {
        if view.contains(end) { return 1 }
        let out = hypot(max(view.minX - end.x, end.x - view.maxX, 0), max(view.minY - end.y, end.y - view.maxY, 0))
        return max(0, 1 - out / (longerSide * ArrowStyle.crowdEdge))
    }

    /// How much an arrow from `start` to `end` counts as leading out of the view: 0 with both ends in it.
    func leaving(from start: CGPoint, to end: CGPoint) -> CGFloat { 1 - presence(of: start) * presence(of: end) }

    /// How an arrow from `start` to `end` is drawn; nil for one drawn in full.
    func fade(from start: CGPoint, to end: CGPoint) -> ArrowFade? {
        guard thinning > 0 else { return nil }
        let atStart = presence(of: start), atEnd = presence(of: end)
        guard atStart * atEnd < 1 else { return nil }
        return ArrowFade(from: atStart >= atEnd ? start : end, reach: longerSide * ArrowStyle.fadeReach, thinning: thinning,
                         nearer: max(atStart, atEnd), farther: min(atStart, atEnd), view: view)
    }
}

/// An arrow drawn less the further it is from its end in view (`ArrowCrowd`).
struct ArrowFade: Equatable {
    /// Its end in view, or the nearer to it.
    let from: CGPoint
    /// How far from there it is at its least, world units.
    let reach: CGFloat
    let thinning: CGFloat
    /// How much each of its ends is in view, `from` the nearer.
    let nearer: CGFloat
    let farther: CGFloat
    let view: CGRect

    /// How strong it is `distance` from `from`, 0 to 1.
    func strength(at distance: CGFloat) -> CGFloat {
        let along = min(distance / reach, 1), knee = ArrowStyle.fadeKnee
        let shape = along < knee.along ? 1 + (knee.strength - 1) * along / knee.along
                                       : knee.strength + (ArrowStyle.fadeLeast - knee.strength) * (along - knee.along) / (1 - knee.along)
        return 1 - thinning * (1 - nearer * (farther + (1 - farther) * shape))
    }

    func strength(at point: CGPoint) -> CGFloat { strength(at: point.distance(to: from)) }

    /// How strong it is where it is strongest: at `from`, and at a head or a mark there.
    var strongest: CGFloat { strength(at: 0) }

    /// Whether it is too faint to see anywhere.
    var isGone: Bool { strongest < ArrowStyle.fadeGone }

    /// The line's pieces in rings round `from`, each ring drawn at one strength: a path for each that has some of it, the farthest first.
    /// More rings the more it is thinned, so no step from one to the next shows. A piece out of view is left out.
    func rings(of line: CGPath) -> [(strength: CGFloat, path: CGPath)] {
        let count = max(1, Int((thinning * CGFloat(ArrowStyle.fadeRings)).rounded(.up)))
        func ring(at distance: CGFloat) -> Int { min(Int(distance / reach * CGFloat(count)), count) }
        // The last is all that is further than the reach.
        var paths = [CGMutablePath?](repeating: nil, count: count + 1)
        var last: (ring: Int, end: CGPoint)?
        func add(_ piece: Cubic, to ring: Int) {
            let path = paths[ring] ?? CGMutablePath()
            paths[ring] = path
            CubicChain(piece).add(to: path, continuing: last.map { $0.ring == ring && $0.end == piece.start } ?? false)
            last = (ring, piece.end)
        }
        let margin = reach * ArrowStyle.crowdEdge, near = view.insetBy(dx: -margin, dy: -margin)
        line.forEachPiece { piece, _ in
            let box = CGRect(enclosing: [piece.start, piece.control1, piece.control2, piece.end])
            guard box.touches(near) else { return }
            // One too short to cross a ring is in one, as good as.
            let steps = max(box.width, box.height) < reach / CGFloat(count) ? 1 : ArrowStyle.fadeSamples
            var from: CGFloat = 0, at = ring(at: piece.start.distance(to: self.from))
            var before = (t: CGFloat(0), distance: piece.start.distance(to: self.from))
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps), distance = piece.point(at: t).distance(to: self.from), next = ring(at: distance)
                // Each ring's edge it crosses on the way, one after another.
                while at != next {
                    let edge = CGFloat(next > at ? at + 1 : at) * reach / CGFloat(count)
                    let part = (edge - before.distance) / (distance - before.distance)
                    let cut = max(from, before.t + (t - before.t) * min(max(part, 0), 1))
                    if cut > from { add(piece.trimmed(from: from, to: cut), to: at) }
                    from = cut
                    at += next > at ? 1 : -1
                }
                before = (t, distance)
            }
            if from < 1 { add(piece.trimmed(from: from, to: 1), to: at) }
        }
        return paths.indices.reversed().compactMap { index in
            paths[index].map { (strength(at: index == count ? reach : (CGFloat(index) + 0.5) * reach / CGFloat(count)), $0) }
        }
    }

    /// The subpaths of what an arrow has at its ends (heads, marks), each whole, as strong as the line is there.
    func ends(of path: CGPath) -> [(strength: CGFloat, path: CGPath)] {
        var found: [(strength: CGFloat, path: CGMutablePath)] = []
        path.forEachPiece { piece, startsSubpath in
            if startsSubpath { found.append((strength(at: piece.start), CGMutablePath())) }
            CubicChain(piece).add(to: found[found.count - 1].path, continuing: !startsSubpath)
        }
        return found.map { ($0.strength, $0.path) }
    }
}

extension CGContext {
    /// Strokes an arrow's line at `opacity`, less as it fades: in the color, width and joins set, its ends butted where it fades, so
    /// that nothing shows twice where one ring goes on into the next.
    func stroke(_ line: CGPath, fading fade: ArrowFade?, opacity: CGFloat) {
        saveGState()
        if fade != nil { setLineCap(.butt) }
        for (strength, path) in fade?.rings(of: line) ?? [(1, line)] {
            setAlpha(strength * opacity)
            addPath(path)
            strokePath()
        }
        restoreGState()
    }

    /// Strokes, or fills, the heads and the marks at an arrow's ends, each as strong as its line is there.
    func draw(ends path: CGPath, fading fade: ArrowFade, opacity: CGFloat, filled: Bool = false) {
        saveGState()
        for (strength, path) in fade.ends(of: path) {
            setAlpha(strength * opacity)
            addPath(path)
            if filled { fillPath() } else { strokePath() }
        }
        restoreGState()
    }
}

extension RenderContext {
    /// How an arrow fades where the frame draws it as itself on its board (`ArrowLevels.fade(of:)`); nil for one drawn in full.
    @MainActor
    func fade(of id: ShapeID) -> ArrowFade? { shownThrough == nil ? service(ArrowLevels.self)?.fade(of: id) : nil }
}

extension ArrowStyle {
    /// How many arrows in view lead out of it before they are thinned at all, and from how many on in full.
    nonisolated static let crowdFrom: CGFloat = 20
    nonisolated static let crowdFull: CGFloat = 60
    /// An end this share of the view's longer side out of it is out of view altogether.
    nonisolated static let crowdEdge: CGFloat = 0.05
    /// An arrow that leads out of the view fades over this share of the view's longer side, to `fadeLeast` of its strength; by the
    /// knee, that share of the way there, it has come down to the knee's.
    nonisolated static let fadeReach: CGFloat = 0.3
    nonisolated static let fadeKnee: (along: CGFloat, strength: CGFloat) = (0.35, 0.75)
    nonisolated static let fadeLeast: CGFloat = 0.12
    /// Fainter than this everywhere, it isn't drawn.
    nonisolated static let fadeGone: CGFloat = 0.02
    /// How many rings of one strength each a fade is drawn in, at the most, and how many points of a curve are asked which it is in.
    nonisolated static let fadeRings = 12
    nonisolated static let fadeSamples = 24
}
