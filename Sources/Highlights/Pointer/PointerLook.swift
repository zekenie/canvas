import AppKit
import Canvas
import CoreGraphics
import Geometry
import Neighbors
import Palette

/// Pointer: the agent's own pointer flies to the thing and taps it, and that comes up, as with Lift; it stays by its edge with its few words.
/// Asked for one thing after another it goes from each to the next, and several at once it touches in the order they were named.
@MainActor
final class PointerLook: RaisingLook {
    let leaves = PointerStyle.leaves
    let lifting = Lifting()
    private let ink = PointerDart()
    private var words: [PointerWords]?
    private var kept: (scene: Int, made: Made, trip: PointerTrip?)?
    /// Where the last highlight's pointer stood as this one took it on; and whether the next one has taken on this.
    private var taken: (tip: CGPoint, turn: CGFloat)?
    private var isPassedOn = false
    private var edges: (seen: Seen, labels: [(name: String, view: CGRect, occupied: [CGRect], edge: PointerEdge)], before: [String: CGFloat])?

    // MARK: Its way

    /// What a way was worked out for: it holds until this is another.
    private struct Made: Equatable {
        let starts: Duration
        let board: BoardID
        let clear: [CGRect]
        let things: [CGRect]
    }

    private func trip(_ scene: HighlightScene) -> PointerTrip? {
        if let kept, kept.scene == scene.id { return kept.trip }
        let editor = scene.editor, clear = editor.clearView
        let made = Made(starts: scene.shown.starts, board: editor.board, clear: [clear.rect] + clear.covered, things: scene.places.flatMap { $0.map { [$0.thing, $0.card] } ?? [.null] })
        if let kept, kept.made == made, let trip = kept.trip, holds(trip, scene) {
            self.kept = (scene.id, made, trip)
            return trip
        }
        if words == nil { words = scene.highlight.words.map(PointerWords.ways) ?? [] }
        let isFirst = scene.shown.starts == scene.shown.began, before = kept.flatMap { $0.made.starts == made.starts && $0.made.board == made.board ? $0.trip : nil }
        let trip = PointerTrip(scene, saying: words ?? [], taking: isFirst ? taken : nil, instead: before)
        kept = (scene.id, made, trip)
        return trip
    }

    /// Whether the way worked out is still good for where the view is headed: about as near, and, where any of it can be seen from there, with the
    /// pointer at one that can.
    private func holds(_ trip: PointerTrip, _ scene: HighlightScene) -> Bool {
        let camera = scene.editor.cameraTarget, view = scene.editor.clearView.rect
        guard camera != trip.camera else { return true }
        func isSeen(_ place: HighlightPlace?) -> Bool { place.map { EdgeLayout.isIn(camera.toView($0.thing), view) } ?? false }
        return abs(log(trip.camera.zoom / camera.zoom)) < HighlightsStyle.wordsKeep && (isSeen(scene.places[trip.last.target]) || !scene.places.contains(where: isSeen))
    }

    private func moment(_ trip: PointerTrip, _ scene: HighlightScene) -> PointerTrip.Moment {
        let time = scene.clock.started, last = trip.last
        guard !scene.clock.isReduced else { return PointerTrip.Moment(tip: last.stand.places(from: scene.editor.camera).rest, turn: last.stand.turn, open: 1) }
        // What was up before it touched it doesn't move it back.
        let thing = things(scene).first { $0.id == scene.places[last.target]?.shape }
        let up = thing.map { $0.before == nil && $0.since <= time - last.touch + 1 ? $0.height : 0 } ?? 0
        return trip.moment(at: time, up: up, from: scene.editor.camera)
    }

    /// Whether the pointer is over the board: with what it stays at out of the view, and that at rest, it is at the view's edge.
    private func isOver(_ trip: PointerTrip, _ scene: HighlightScene) -> Bool { scene.clock.since < 0 || scene.places[trip.last.target]?.isInView == true }

    func follow(_ before: HighlightScene, at places: [HighlightPlace?]) {
        keepUp(from: before, at: places)
        taken = (before.shown.look as? PointerLook)?.passOn(before)
    }

    /// Where it stands, for the next highlight's to go on from: it has no pointer of its own any more. Nil where there is none to take on.
    private func passOn(_ scene: HighlightScene) -> (tip: CGPoint, turn: CGFloat)? {
        guard !isPassedOn, !scene.clock.isReduced, scene.clock.left < PointerStyle.waits, let trip = trip(scene), isOver(trip, scene) else { return nil }
        let now = moment(trip, scene)
        isPassedOn = true
        return (now.tip, now.turn)
    }

    // MARK: When

    func things(_ scene: HighlightScene) -> [Lifted] {
        lifting.things(scene) { shapes in
            let rises = trip(scene)?.rises ?? [:]
            return shapes.map { scene.clock.started - ($0.targets.compactMap { rises[$0] }.min() ?? .infinity) }
        }
    }

    /// From when the view comes to rest.
    private func since(_ scene: HighlightScene, _ time: (PointerTrip) -> Double) -> Double {
        scene.clock.isReduced ? 0 : trip(scene).map { time($0) - scene.clock.travel } ?? 0
    }

    func settles(_ scene: HighlightScene) -> Double { since(scene) { $0.ends } + (scene.clock.isReduced ? PointerStyle.fades : LiftStyle.settles) }
    func lights(_ scene: HighlightScene) -> Double { since(scene) { $0.last.touch + LiftStyle.lights } }
    func reads(_ scene: HighlightScene) -> Double { since(scene) { $0.ends } }

    // MARK: Drawing

    func drawOver(_ scene: HighlightScene, in cg: CGContext) {
        guard let trip = trip(scene), let place = scene.places[trip.last.target], isOver(trip, scene) else { return }
        let clock = scene.clock, last = trip.last, still = ramp(clock.since, 0, PointerStyle.fades, .linear) * (1 - ramp(clock.left, 0, PointerStyle.fades, .linear))
        // With no room for its words beside it, they stand by the card on their own: what was sent is always said.
        if scene.shown.words != nil, last.stand.words == nil, place.isInView {
            let says = ramp(clock.started - last.touch, PointerStyle.saysAfter, LiftStyle.wordsAppear) * (1 - ramp(clock.left, 0, PointerStyle.closes))
            scene.sayUnder(place, lifting, opacity: clock.isReduced ? still : says, in: cg)
        }
        var now = moment(trip, scene)
        guard !clock.isReduced else { return ink.draw(now, out: last.stand.out, words: last.stand.words, opacity: still, isDark: scene.isDark, in: cg) }
        now.open *= 1 - ramp(clock.left, 0, PointerStyle.closes, .linear)
        guard !isPassedOn else { return ink.draw(now, out: last.stand.out, words: last.stand.words, hasDart: false, isDark: scene.isDark, in: cg) }
        // It lets go: its words in, then back the way it came, and out.
        now.tip = now.tip + last.stand.out * (PointerStyle.backsAway * ramp(clock.left, 60, 200, .into))
        ink.draw(now, out: last.stand.out, words: last.stand.words, opacity: 1 - ramp(clock.left, 90, 170, .linear), isDark: scene.isDark, in: cg)
    }

    func draw(_ scene: HighlightScene, in minimap: MinimapContext) {
        let clock = scene.clock, cg = minimap.cg, dart = PointerStyle.dart[dark: scene.isDark].cgColor, halo = PointerStyle.haloColor[dark: scene.isDark].cgColor
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.setAlpha((clock.isReduced ? 1 : ramp(clock.started, 0, PointerStyle.mapAppears, .linear)) * (1 - ramp(clock.left, 0, PointerStyle.fades, .linear)))
        for place in scene.places.lazy.compactMap({ $0 }) {
            if case .line(let strokes) = place.form {
                minimap.stroke(strokes.line, width: PointerStyle.mapStroke, color: dart, halo: halo)
                continue
            }
            let isRegion = scene.editor.document[place.shape].map(scene.editor.registry.isContainer) ?? false
            let path = CGPath(roundedRect: minimap.toMinimap(place.card).insetBy(dx: -0.5, dy: -0.5), cornerWidth: 1, cornerHeight: 1, transform: nil)
            cg.addPath(path)
            cg.setStrokeColor(isRegion ? dart : halo)
            cg.setLineWidth(isRegion ? PointerStyle.mapLine : 2)
            cg.strokePath()
            cg.addPath(path)
            cg.setFillColor(isRegion ? dart.copy(alpha: 0.25) ?? dart : dart)
            cg.fillPath()
        }
    }

    // MARK: At the view's edge

    /// The board as the labels were placed on it. While `isLike`, one that was there keeps its place along the edge.
    private struct Seen: Equatable {
        let camera: Camera
        let revision: Int
        let layout: Int
        let clear: CGRect
        let board: BoardID

        func isLike(_ other: Seen) -> Bool { board == other.board && clear == other.clear }
    }

    /// The pointer itself, turned toward the thing. For one on another board, which has no way from here, the app's own pill in its colors.
    func label(_ name: String, for view: CGRect?, in editor: CanvasEditor, clearOf occupied: inout [CGRect]) -> EdgeLabel {
        guard let view else {
            return .pill(name, lead: .drawn(Self.drawLead), for: nil, in: editor, clearOf: &occupied) { isDark, touch in
                EdgePill.Look(fill: NSColor(PointerStyle.edgeFill(touch, isDark: isDark)), ink: NSColor(PointerStyle.edgeInk), edge: isDark ? nil : NSColor(PointerStyle.rim))
            }
        }
        let edge = edge(name, for: view, in: editor, clearOf: &occupied), ink = ink
        return EdgeLabel(rect: edge.dart.union(edge.pill), angle: edge.angle) { scene, touch, _, cg in edge.draw(scene, touch, with: ink, in: cg) }
    }

    /// Asked for as the pointer moves over the canvas too: worked out once for a view of the board.
    private func edge(_ name: String, for view: CGRect, in editor: CanvasEditor, clearOf occupied: inout [CGRect]) -> PointerEdge {
        let seen = Seen(camera: editor.camera, revision: editor.revision, layout: editor.layoutRevision, clear: editor.clearView.rect, board: editor.board), asked = occupied
        if edges?.seen != seen {
            let last = edges.flatMap { $0.seen.isLike(seen) ? $0.labels : nil } ?? []
            edges = (seen, [], Dictionary(last.map { ($0.name, $0.edge.along) }, uniquingKeysWith: { first, _ in first }))
        }
        if let known = edges?.labels.first(where: { $0.name == name && $0.view == view && $0.occupied == asked })?.edge {
            occupied += known.takes
            return known
        }
        let edge = PointerEdge(name, for: view, in: editor, clearOf: asked, keeping: edges?.before[name])
        occupied += edge.takes
        edges?.labels.append((name, view, asked, edge))
        return edge
    }

    /// A small dart, lying as a pointer does.
    private static func drawLead(in cg: CGContext) {
        let small = EdgePill.leadSide / PointerStyle.long * 0.9
        cg.scaleBy(x: small, y: small)
        cg.translateBy(x: -PointerStyle.long * 0.36, y: -PointerStyle.long * 0.36)
        cg.addPath(PointerDart.outline(turned: .pi / 4))
        cg.setFillColor(PointerStyle.edgeInk.cgColor)
        cg.fillPath()
    }
}
