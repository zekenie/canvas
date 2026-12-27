import Canvas
import CoreGraphics
import Geometry
import Neighbors
import Selection
import Topology

/// What the pointer taps: a card, or the little of an arrow it points at that by, its label or a bit of its line.
struct PointerGoal {
    /// Where it lies, in world units.
    let rect: CGRect
    /// Of a card, the row or the words meant.
    var row: CGRect?
    /// How round its corners are, in world units.
    var radius: CGFloat = 0
    var hasArrows = false
    var isRegion = false
    /// What pointing there costs, against another part of the same arrow.
    var cost: CGFloat = 0

    /// It as it comes up, with the view at `camera`.
    func lifted(from camera: Camera) -> LiftedCard {
        LiftedCard(camera.toView(rect), out: max(LiftStyle.grows, hasArrows ? LiftStyle.growsOverHeads * camera.zoom : 0), radius: radius * camera.zoom,
                   isRegion: isRegion, area: .whole, camera: camera)
    }
}

/// Where the pointer stands at one thing once that is up: its tip by the edge, its body off it, and its words, with room for them all. It
/// keeps to a point of the thing, so it stays there as the view moves and zooms.
struct PointerStand {
    private let goal: PointerGoal
    /// The point it keeps to, where the thing lies (world units), and how far off that its tip rests (view points).
    private let on: CGPoint
    private let off: CGPoint
    /// Which way its body lies from its tip, of length one.
    let out: CGPoint
    /// From where its tip rests to where it touched the thing, which lay on the board then; and how much of that way the thing's edge has come
    /// to meet it once that is up.
    private let tap: CGPoint
    private let edge: CGFloat
    /// Nil where there is nothing to say, or no room for it.
    let words: PointerWords?
    /// How dear it is to stand there: less is better.
    let cost: CGFloat

    var turn: CGFloat { out.angle }

    fileprivate init(_ goal: PointerGoal, tip: CGPoint, out: CGPoint, words: PointerWords?, cost: CGFloat, from camera: Camera) {
        let card = goal.lifted(from: camera), flat = card.view, whole = card.rect(1)
        (self.goal, self.out, self.words, self.cost) = (goal, out, words, cost)
        let near = CGPoint(x: min(max(tip.x, whole.minX), whole.maxX), y: min(max(tip.y, whole.minY), whole.maxY))
        on = camera.toWorld(card.lying(near, 1))
        off = tip - near
        // Back along the way its body lies; to a row from the side, level with it.
        func far(_ box: CGRect) -> CGFloat {
            let across = out.x > 0 ? tip.x - box.maxX : box.minX - tip.x, along = out.y > 0 ? tip.y - box.maxY : box.minY - tip.y
            return goal.row == nil ? max(0, across, along) / abs(out.x) : max(tip.x - box.maxX, box.minX - tip.x, 0)
        }
        let way = far(flat)
        tap = goal.row == nil ? out * -way : CGPoint(x: out.x > 0 ? -way : way, y: 0)
        edge = way > 0 ? 1 - far(whole) / way : 0
    }

    /// Where its tip rests, and where it touches the thing, with the view at `camera`.
    func places(from camera: Camera) -> (rest: CGPoint, tap: CGPoint) {
        let rest = goal.lifted(from: camera).raised(camera.toView(on), 1) + off
        return (rest, rest + tap)
    }

    /// How far the thing's edge, this high, has moved it from where it touched to where it rests: 0 to 1.
    func moved(by height: CGFloat) -> CGFloat { min(max(edge * height, 0), 1) }
}

/// Finds where the pointer can stand, with the view at `camera`: under what it points at, where there is room for it and its words. It covers no
/// words, no card and not the minimap where it can help it, and rather no arrow.
@MainActor
struct PointerFooting {
    let editor: CanvasEditor
    let camera: Camera
    /// The part of the view nothing covers, in view points.
    let view: CGRect

    init(_ editor: CanvasEditor, camera: Camera) {
        self.editor = editor
        self.camera = camera
        view = editor.clearView.rect
    }

    /// Whether enough of something shows, once the view is there.
    func isInSight(_ place: HighlightPlace) -> Bool { EdgeLayout.isIn(camera.toView(place.thing), view) }

    /// The best place at one thing for the pointer with its words, set in one of these ways; without them where there is none.
    func stand(at place: HighlightPlace, saying words: [PointerWords]) -> PointerStand? {
        let isLine = if case .line = place.form { true } else { false }
        let goals = goals(of: place), around = Around(place, goals, words, isLine: isLine, in: self), outlined = isOutlined(place.shape)
        var best: PointerStand?
        for goal in goals { best = stand(at: goal, words, around, isLine: isLine, gap: PointerStyle.rests + (outlined ? PointerStyle.clearOfOutline : 0), under: best) }
        return best
    }

    /// Whether an outline round it takes the room by its edge.
    private func isOutlined(_ id: ShapeID) -> Bool { editor.isSelected(id) || editor.pin?.pinned?.shape == id }

    // MARK: What it taps

    private func goals(of place: HighlightPlace) -> [PointerGoal] {
        guard case .line(let strokes) = place.form else {
            guard let record = editor.document[place.shape] else { return [] }
            return [PointerGoal(rect: place.card, row: place.bands == nil ? nil : place.thing, radius: editor.cornerRadius(of: record), hasArrows: editor.hasArrows(record.id),
                                isRegion: editor.registry.isContainer(record))]
        }
        return goals(along: strokes, of: place.shape)
    }

    /// An arrow is pointed at by its label, else by its middle, else by the nearest place along it with room for the pointer and its words. Never
    /// near an end: there it would point at the card.
    private func goals(along strokes: ShapeStrokes, of arrow: ShapeID) -> [PointerGoal] {
        let line = LineSamples(strokes.line, every: 3), half = strokes.width / 2, inner = view.insetBy(dx: 40, dy: 40)
        let pill = editor.wordsPill(on: arrow), gap = editor.shapeContext.geometry(of: arrow)?.label
        func isSeen(_ point: CGPoint) -> Bool { inner.contains(camera.toView(point)) }
        func bit(_ at: CGPoint, _ cost: CGFloat) -> PointerGoal {
            PointerGoal(rect: CGRect(x: at.x - half, y: at.y - half, width: half * 2, height: half * 2), radius: half, cost: cost)
        }
        let seen = (1..<40).map { CGFloat($0) / 40 }.filter { isSeen(line.along($0).at) }, middle = line.along(seen.isEmpty ? 0.5 : seen[seen.count / 2]).at
        let shown = pill.flatMap { isSeen($0.center) ? $0 : nil }, from = shown?.center ?? middle
        var goals = shown.map { [PointerGoal(rect: $0, radius: $0.height / 2)] } ?? []
        let long = line.length * camera.zoom, ends = min(48, long * 0.35)
        for part in stride(from: CGFloat(0.1), through: 0.9, by: 0.025) {
            let at = line.along(part).at
            guard isSeen(at), part * long >= ends, (1 - part) * long >= ends, gap?.insetBy(dx: -line.length * 0.03, dy: -line.length * 0.03).contains(at) != true else { continue }
            goals.append(bit(at, (pill == nil ? 0 : 60) + at.distance(to: from) * camera.zoom * 0.6))
        }
        return goals.isEmpty ? [bit(middle, 0)] : goals
    }

    // MARK: Where it could stand

    private struct Spot {
        let tip: CGPoint
        let out: CGPoint
        let cost: CGFloat
    }

    /// Every place it could stand, the best first, each with what it costs. A card, a note or a frame is pointed at from below: at its right
    /// corner, then along that edge leftward, as what comes from the side points at a row, which lies level, and its title is on top. Then the
    /// same from the left, then from above at the right, then from the sides, low. A row is pointed at from its right end, from below and then
    /// from above, and then from its left end.
    private func spots(_ goal: PointerGoal, gap: CGFloat) -> [Spot] {
        let card = goal.lifted(from: camera), whole = card.rect(1), slant = CGFloat(0.5).squareRoot()
        var spots: [Spot] = []
        func at(_ x: CGFloat, _ y: CGFloat, _ right: Bool, _ low: Bool, _ cost: CGFloat) {
            spots.append(Spot(tip: CGPoint(x: x, y: y), out: CGPoint(x: right ? slant : -slant, y: low ? slant : -slant), cost: cost))
        }
        // Of a card that is partly out of the view it points at the part that is in it.
        let part = view.insetBy(dx: PointerStyle.insetOnCard, dy: PointerStyle.insetOnCard)
        if let row = goal.row {
            let band = card.raised(camera.toView(row), 1), right = min(whole.maxX + gap, max(part.maxX, part.minX)), left = max(whole.minX - gap, part.minX)
            for down in [2, min(7, band.height * 0.3)] {
                at(right, band.midY + down, true, true, down)
                at(right, band.midY - down, true, false, 40 + down)
                at(left, band.midY + down, false, true, 160 + down)
                at(left, band.midY - down, false, false, 200 + down)
            }
            return spots
        }
        let seen = whole.intersection(part), r = seen.isNull || seen.width <= 0 || seen.height <= 0 ? whole : seen
        // In by what a round corner gives.
        let corner = gap * slant - 0.29 * min(card.radius, 10)
        at(r.maxX + corner, r.maxY + corner, true, true, 0)
        for along in stride(from: 14, to: r.width * 0.85, by: 6) { at(r.maxX - along, r.maxY + gap, true, true, 6 + along * 0.3) }
        at(r.minX - corner, r.maxY + corner, false, true, 80)
        for along in stride(from: 14, to: r.width * 0.85, by: 6) { at(r.minX + along, r.maxY + gap, false, true, 86 + along * 0.3) }
        at(r.maxX + corner, r.minY - corner, true, false, 90)
        for up in stride(from: 24, to: r.height * 0.7, by: 12) {
            at(r.maxX + gap, r.maxY - up, true, true, 130 + up)
            at(r.minX - gap, r.maxY - up, false, true, 160 + up)
        }
        return spots
    }

    // MARK: What it would cover

    /// What stands round what is pointed at, and what each square point over it costs.
    @MainActor
    private struct Around {
        var things: [(rect: CGRect, weight: CGFloat)] = []
        /// Points of every arrow's line there, and of the line meant.
        var lines: [CGPoint] = []
        var own: [CGPoint] = []

        init(_ place: HighlightPlace, _ goals: [PointerGoal], _ words: [PointerWords], isLine: Bool, in footing: PointerFooting) {
            let editor = footing.editor, camera = footing.camera
            let widest = words.map(\.size.width).max() ?? 0, highest = words.map(\.size.height).max() ?? 0
            let reach = CGSize(width: PointerStyle.wordsFrom.width + widest + 24, height: PointerStyle.wordsFrom.height + highest + PointerStyle.long)
            let area = goals.reduce(CGRect.null) { $0.union($1.lifted(from: camera).rect(1)) }.insetBy(dx: -reach.width, dy: -reach.height).intersection(footing.view)
            guard !area.isNull, !area.isEmpty else { return }
            let found = editor.surroundings(in: area, lines: 6, from: camera)
            // By an arrow only its own things and its cards are worth much room: it runs among others all its way.
            var mine: Set<ShapeID> = [place.shape]
            if isLine { for edge in editor.topology?.edges(carriedBy: place.shape) ?? [] { mine.formUnion([edge.source, edge.target]) } }
            func weight(_ shape: ShapeID) -> CGFloat { isLine && !mine.contains(shape) ? 2 : 20 }
            things = found.covered.map { ($0.insetBy(dx: -6, dy: -6), 20) }
                + found.labels.map { ($0.rect.insetBy(dx: -1, dy: -1), weight($0.shape)) }
                + found.names.map { ($0.rect.insetBy(dx: -2, dy: -2), weight($0.shape)) }
                + found.cards.filter { isLine || $0.shape != place.shape }.map { ($0.rect.insetBy(dx: -3, dy: -3), weight($0.shape)) }
            lines = found.lines.map(\.at)
            guard case .line(let strokes) = place.form else { return }
            let near = area.insetBy(dx: -6, dy: -6)
            own = LineSamples(strokes.line, every: 3).points.map { camera.toView($0) }.filter(near.contains)
        }

        /// What a box over them costs: its own thing, as that is up, less than the rest, and an arrow that runs under it, `line` for each point.
        func cost(_ box: CGRect, _ thing: CGRect, line: CGFloat) -> CGFloat {
            func near(_ points: [CGPoint], _ by: CGFloat) -> CGFloat {
                let grown = box.insetBy(dx: -by, dy: -by)
                return points.reduce(0) { $0 + (grown.contains($1) ? 1 : 0) }
            }
            return things.cost(of: box) + [(rect: thing, weight: 8)].cost(of: box) + near(lines, 5) * line + near(own, 3) * 60
        }
    }

    /// The best place at one goal, or `best` where that is no dearer.
    private func stand(at goal: PointerGoal, _ words: [PointerWords], _ around: Around, isLine: Bool, gap: CGFloat, under best: PointerStand?) -> PointerStand? {
        let whole = goal.lifted(from: camera).rect(1), inner = view.insetBy(dx: PointerStyle.inset, dy: PointerStyle.inset).insetBy(dx: -0.01, dy: -0.01)
        var found: (spot: Spot, words: PointerWords?, cost: CGFloat)?
        // An arrow's words stay with the pointer: by themselves they would read as the arrow's own.
        let none: CGFloat = words.isEmpty ? 0 : isLine ? PointerStyle.outOfView / 2 : PointerStyle.noWords
        let ways = words.enumerated().map { (words: Optional($1), cost: CGFloat($0) * PointerStyle.moreLines) } + [(words: nil, cost: none)]
        let spots = spots(goal, gap: gap)
        for way in ways {
            for spot in spots {
                var cost = goal.cost + spot.cost + way.cost
                /// Counts a box in, and says whether this can still be the best.
                func isBest(with box: CGRect, line: CGFloat) -> Bool {
                    cost += (inner.contains(box) ? 0 : PointerStyle.outOfView) + around.cost(box, whole, line: line)
                    return cost < found?.cost ?? best?.cost ?? .infinity
                }
                func body(_ along: CGFloat, _ round: CGFloat) -> CGRect {
                    CGRect(origin: spot.tip + spot.out * along, size: .zero).insetBy(dx: -round, dy: -round)
                }
                guard isBest(with: body(22, 10), line: 10), isBest(with: body(8, 3), line: 10) else { continue }
                if let pill = way.words?.box(spot.out), !isBest(with: pill.offsetBy(dx: spot.tip.x, dy: spot.tip.y), line: 6) { continue }
                found = (spot, way.words, cost)
            }
        }
        guard let found else { return best }
        return PointerStand(goal, tip: found.spot.tip, out: found.spot.out, words: found.words, cost: found.cost, from: camera)
    }
}
