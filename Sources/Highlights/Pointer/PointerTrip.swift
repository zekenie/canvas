import Canvas
import CoreGraphics
import Foundation
import Geometry

/// The pointer's way to what is pointed at, worked out once, for where the view comes to rest: where it comes from, where it stands at each
/// thing it goes to, and when it touches each. Where it is at a moment (`moment`) follows from that and from the view as it is then: it flies to
/// where the thing is on screen, while the view is on its way too. Times are milliseconds since it set off.
struct PointerTrip {
    /// How it sets off, which is as it was whatever changes later.
    struct Start {
        /// Its tip, in view points, and which way its body lay from that.
        let from: CGPoint
        let turn: CGFloat
        /// Whether it stood on the board there: the last highlight's pointer, which this one takes on.
        let isRun: Bool
        /// How far it has to go, and when it is there.
        let far: CGFloat
        let land: Double
    }

    /// A thing it goes to, by its place among the targets.
    struct Stop {
        let target: Int
        let stand: PointerStand
        let touch: Double
    }

    let start: Start
    /// In order. At the last it stays, with the words.
    let stops: [Stop]
    /// When each target comes up: as it is touched, those it doesn't go to in their turn after that.
    let rises: [Int: Double]
    /// The view it was worked out for.
    let camera: Camera

    var last: Stop { stops[stops.count - 1] }
    /// When all of them are up, but for their jump.
    var ends: Double { rises.values.max() ?? last.touch }

    // MARK: Where it is

    struct Moment {
        /// Its tip, in view points, and which way its body lies from that.
        var tip: CGPoint
        var turn: CGFloat
        /// 0 on the board, 1 in the air.
        var high: CGFloat = 0
        /// How much of its words is out.
        var open: CGFloat = 0
    }

    /// The pointer at a time, with the view at `camera` and what it stays at `up` this high.
    func moment(at time: Double, up: CGFloat, from camera: Camera) -> Moment {
        guard let next = stops.firstIndex(where: { time < $0.touch }) else {
            // There. The card comes up under it and moves it back, never through its edge, and it goes on to where it rests.
            let (rest, tap) = last.stand.places(from: camera), since = time - last.touch
            return Moment(tip: tap + (rest - tap) * max(ramp(since, 0, PointerStyle.back), last.stand.moved(by: up)), turn: last.stand.turn,
                          open: ramp(since, PointerStyle.opensAfter, PointerStyle.opens, .linear))
        }
        let to = stops[next], out = to.stand.out, (rest, tap) = to.stand.places(from: camera)
        guard next > 0 else {
            // In one line: it leaves the way it stood and comes in the way it will, so it never crosses the words it points at. The tap is the end of it.
            let part = CGFloat(min(max(time / start.land, 0), 1)), along = start.isRun ? settled(part) : PointerStyle.enters(part)
            let over = rest + out * PointerStyle.hovers, bend = min(start.far * 0.2, 80)
            let off = start.isRun ? CGPoint(angle: start.turn, length: bend * 0.7) : (over - start.from) * 0.33
            let down = pow(CGFloat(max(1 + (time - to.touch) / PointerStyle.down, 0)), 2.2)
            return Moment(tip: Cubic(start.from, start.from + off, over + out * bend, over).point(at: along) + (tap - over) * down,
                          turn: start.turn + turn(start.turn, to.stand.turn) * Ease.inOut(part), high: start.isRun ? sin(.pi * along) : 1 - along * along)
        }
        // From one to the next, over the board: off the way it stood and in the way it will.
        let before = stops[next - 1], from = before.stand.places(from: camera).tap, far = from.distance(to: tap), bend = min(max(far * 0.22, 26), 90)
        let along = 0.5 - 0.5 * cos(.pi * CGFloat((time - before.touch) / (to.touch - before.touch)))
        return Moment(tip: Cubic(from, from + before.stand.out * bend, tap + out * bend, tap).point(at: along),
                      turn: before.stand.turn + turn(before.stand.turn, to.stand.turn) * along, high: sin(.pi * along) * min(max(far / 160, 0.4), 1))
    }
}

// MARK: - The way worked out

extension PointerTrip {
    /// Nil where none of it is on the board shown. `taken` is where the last highlight's pointer stands, for one that takes that on; `before` the
    /// way worked out for this same start, where something has changed since: it stays where it is then, if that can still be seen.
    @MainActor
    init?(_ scene: HighlightScene, saying words: [PointerWords], taking taken: (tip: CGPoint, turn: CGFloat)?, instead before: PointerTrip?) {
        let editor = scene.editor, camera = editor.cameraTarget, footing = PointerFooting(editor, camera: camera)
        let places = scene.places.enumerated().compactMap { index, place in place.map { (index: index, place: $0) } }, seen = places.filter { footing.isInSight($0.place) }
        // In the order they were named, which is that of the steps where they are steps; it stays at the last of them.
        let round = seen.isEmpty ? places : seen
        guard let last = before.flatMap({ before in round.first { $0.index == before.last.target } }) ?? round.last, let stand = footing.stand(at: last.place, saying: words)
        else { return nil }
        let others = round.filter { $0.index != last.index }, goesRound = round.count <= PointerStyle.visits
        var stands: [(index: Int, stand: PointerStand)] = [(last.index, stand)]
        if goesRound { stands = others.compactMap { one in footing.stand(at: one.place, saying: []).map { (one.index, $0) } } + stands }
        let start = before?.start ?? Start(to: stands[0].stand, from: scene, camera: camera, view: footing.view, taking: taken)

        var touch = start.land + PointerStyle.late, stops: [Stop] = [], at: CGPoint?
        for (index, stand) in stands {
            let tap = stand.places(from: camera).tap
            if let at { touch += PointerStyle.hop(at.distance(to: tap)) }
            stops.append(Stop(target: index, stand: stand, touch: touch))
            at = tap
        }
        var rises = Dictionary(uniqueKeysWithValues: stops.map { ($0.target, $0.touch) })
        if !goesRound, let at {
            // The rest come up after it, the nearest first.
            let far = others.map { (index: $0.index, far: camera.toView($0.place.thing).center.distance(to: at)) }.sorted { $0.far < $1.far }
            for (count, one) in far.enumerated() { rises[one.index] = touch + min(Double(count + 1) * PointerStyle.wave, PointerStyle.mostWave) }
        }
        for one in places where rises[one.index] == nil { rises[one.index] = start.land + PointerStyle.late }
        (self.start, self.stops, self.rises, self.camera) = (start, stops, rises, camera)
    }
}

extension PointerTrip.Start {
    @MainActor
    fileprivate init(to stand: PointerStand, from scene: HighlightScene, camera: Camera, view: CGRect, taking taken: (tip: CGPoint, turn: CGFloat)?) {
        let goal = stand.places(from: camera).rest, travel = scene.clock.travel
        var from = CGPoint.zero
        if let taken {
            from = taken.tip
        } else {
            // In from behind the view as that goes, so it overtakes it and is there first; where the view stays, straight in along its own line.
            var way = stand.out * -1, at = goal, most = PointerStyle.comesFrom
            if travel > 0, let left = scene.shown.from {
                let went = (camera.toWorld(view.center) - left.toWorld(view.center)) * camera.zoom
                if went.length > PointerStyle.outside { (way, at, most) = (went.normalized, view.center, .infinity) }
            }
            let across = ((way.x > 0 ? at.x - view.minX : view.maxX - at.x) + PointerStyle.outside) / max(abs(way.x), 1e-6)
            let along = ((way.y > 0 ? at.y - view.minY : view.maxY - at.y) + PointerStyle.outside) / max(abs(way.y), 1e-6)
            from = at - way * min(across, along, most)
        }
        let far = from.distance(to: goal)
        self.init(from: from, turn: taken?.turn ?? stand.turn, isRun: taken != nil, far: far, land: max(PointerStyle.reach(far), travel))
    }
}
