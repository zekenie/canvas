import Canvas
import CoreGraphics
import Geometry
import Topology

/// Where a highlight's words stand: which of the places their style offers, chosen once for a zoom and a view, so they don't hop from side to
/// side while the view moves.
struct WordsSpot {
    let index: Int
    /// None of them was in the view: they stand at the first, moved into it.
    let isMoved: Bool
    let zoom: CGFloat
    let view: CGSize
}

/// A place words may stand, by their middle in view points; the least dear is taken, of equals the first.
struct WordsPlace {
    var middle: CGPoint
    /// What it costs before anything it would lie over is counted.
    var cost: CGFloat = 0
}

extension HighlightScene {
    /// Draws the words beside a card or a row at the first of `spots` that is free, else the one in view that covers least: words that were sent
    /// are always seen.
    func sayBeside(_ place: HighlightPlace, _ spots: (CGSize) -> [CGPoint], opacity: CGFloat, in cg: CGContext) {
        guard opacity > 0, let pill = shown.words else { return }
        let places = spots(pill.size).map { WordsPlace(middle: $0) }
        say(pill, at: places, opacity: opacity, in: cg) { around in
            let taken = around.taken(own: Set(self.places.compactMap { $0?.shape }))
            return taken.cost
        }
    }

    /// Draws the words of an arrow by its label, or by the middle of its line: close to it, off the line, and off others where there is a choice.
    func sayAlong(_ place: HighlightPlace, _ strokes: ShapeStrokes, off: CGFloat, opacity: CGFloat, in cg: CGContext) {
        guard opacity > 0, let pill = shown.words else { return }
        let camera = editor.camera, line = LineSamples(strokes.line, every: 3), size = pill.size
        let own = line.points.map { camera.toView($0) }, spot = spot(on: line, of: place, strokes: strokes), middle = spot.center
        var places: [WordsPlace] = []
        for side: CGFloat in [1, -1] {
            for along in stride(from: -size.width / 2 - 60, through: size.width / 2 + 60, by: 6) {
                places.append(WordsPlace(middle: CGPoint(x: middle.x + along, y: middle.y + side * (spot.height / 2 + off + size.height / 2)),
                                         cost: abs(along) * 0.5 + (side < 0 ? 12 : 0)))
            }
        }
        for u in stride(from: CGFloat(0.06), to: 0.95, by: 0.03) {
            let (at, way) = line.along(u), view = camera.toView(at), across = CGVector(dx: -sin(way), dy: cos(way))
            let out = off + abs(across.dx) * size.width / 2 + abs(across.dy) * size.height / 2
            for side: CGFloat in [1, -1] {
                let at = CGPoint(x: view.x + across.dx * out * side, y: view.y + across.dy * out * side)
                places.append(WordsPlace(middle: at, cost: 30 + hypot(at.x - middle.x, at.y - middle.y) * 0.5))
            }
        }
        let ends = Set(editor.topology?.edges(carriedBy: place.shape).flatMap { [$0.source, $0.target] } ?? []).union([place.shape])
        say(pill, at: places, lines: 6, opacity: opacity, in: cg) { around in
            var things = (around.cards + around.names + around.labels).map { (rect: $0.rect, weight: ends.contains($0.shape) ? CGFloat(20) : 3) }
            things += around.covered.map { (rect: $0, weight: HighlightsStyle.underCover) }
            let others = around.lines.filter { $0.shape != place.shape }.map(\.at)
            return { box in
                func near(_ points: [CGPoint], _ by: CGFloat) -> CGFloat {
                    let grown = box.insetBy(dx: -by, dy: -by)
                    return points.reduce(0) { $0 + (grown.contains($1) ? 1 : 0) }
                }
                func away(_ point: CGPoint) -> CGFloat { hypot(max(box.minX - point.x, point.x - box.maxX, 0), max(box.minY - point.y, point.y - box.maxY, 0)) }
                // Further than this they read as somebody else's.
                let far = max((own.map(away).min() ?? 0) - 40, 0)
                return things.cost(of: box) + near(own, off * 0.6) * 60 + near(others, 3) * 6 + far * 200
            }
        }
    }

    /// What of an arrow words stand by: its label, else a point of its line: the middle of it, or of what is in view.
    func spot(on line: LineSamples, of place: HighlightPlace, strokes: ShapeStrokes) -> CGRect {
        let camera = editor.camera, view = editor.clearView.rect.insetBy(dx: 40, dy: 40)
        if let label = editor.shapeContext.geometry(of: place.shape)?.label, case let label = camera.toView(label), view.contains(label.center) { return label }
        let shown = (1..<40).map { CGFloat($0) / 40 }.filter { view.contains(camera.toView(line.along($0).at)) }
        let at = camera.toView(line.along(shown.isEmpty ? 0.5 : shown[shown.count / 2]).at), half = strokes.width * camera.zoom / 2
        return CGRect(x: at.x - half, y: at.y - half, width: half * 2, height: half * 2)
    }

    /// Draws the pill at the place kept for this zoom and view, choosing it the first time: the least dear by `dear`, which is made from what
    /// stands round them all and says what a box would cost.
    private func say(_ pill: WordsPill, at places: [WordsPlace], lines step: CGFloat? = nil, opacity: CGFloat, in cg: CGContext,
                     dear: (Surroundings) -> (CGRect) -> CGFloat) {
        guard !places.isEmpty else { return }
        func box(_ middle: CGPoint) -> CGRect {
            CGRect(x: middle.x - pill.size.width / 2, y: middle.y - pill.size.height / 2, width: pill.size.width, height: pill.size.height)
        }
        let zoom = editor.camera.zoom, size = editor.viewportSize, view = editor.clearView.rect.insetBy(dx: HighlightsStyle.wordsInset, dy: HighlightsStyle.wordsInset)
        if let kept = shown.wordsSpot, kept.view == size, kept.index < places.count, abs(log(kept.zoom / zoom)) < HighlightsStyle.wordsKeep {
            draw(pill, at: places[kept.index].middle, isMoved: kept.isMoved, in: view, opacity: opacity, cg)
            return
        }
        // Those in view, asked of what stands round them alone.
        let inView = places.enumerated().filter { view.contains(box($0.element.middle)) }
        guard !inView.isEmpty else {
            shown.wordsSpot = WordsSpot(index: 0, isMoved: true, zoom: zoom, view: size)
            draw(pill, at: places[0].middle, isMoved: true, in: view, opacity: opacity, cg)
            return
        }
        let around = editor.surroundings(in: inView.reduce(CGRect.null) { $0.union(box($1.element.middle)) }, lines: step)
        let cost = dear(around)
        var best = (index: inView[0].offset, cost: CGFloat.infinity)
        for (index, place) in inView {
            let cost = place.cost + cost(box(place.middle))
            if cost < best.cost - 1e-6 { best = (index, cost) }
        }
        shown.wordsSpot = WordsSpot(index: best.index, isMoved: false, zoom: zoom, view: size)
        draw(pill, at: places[best.index].middle, isMoved: false, in: view, opacity: opacity, cg)
    }

    private func draw(_ pill: WordsPill, at middle: CGPoint, isMoved: Bool, in view: CGRect, opacity: CGFloat, _ cg: CGContext) {
        guard isMoved else { return pill.draw(centeredAt: middle, opacity: opacity, in: cg) }
        let half = CGSize(width: min(pill.size.width, view.width) / 2, height: min(pill.size.height, view.height) / 2)
        pill.draw(centeredAt: CGPoint(x: min(max(middle.x, view.minX + half.width), view.maxX - half.width),
                                      y: min(max(middle.y, view.minY + half.height), view.maxY - half.height)), opacity: opacity, in: cg)
    }
}
