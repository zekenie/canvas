import AppKit
import Canvas
import CoreGraphics
import Geometry
import Palette
import Topology

/// A style that holds what it points at up off the board.
@MainActor
protocol RaisingLook: HighlightLook {
    var lifting: Lifting { get }
    /// What it holds up at a moment, in the order it came up.
    func things(_ scene: HighlightScene) -> [Lifted]
}

extension RaisingLook {
    func painted(_ scene: HighlightScene) -> Set<ShapeID> { Set(things(scene).lazy.map(\.id)) }

    /// On its face as it is up: not where it lies under that, as it fades in, nor while its text is edited, on the board.
    func paint(_ id: ShapeID, _ scene: HighlightScene, in context: OverlayContext) {
        guard !context.isForBoard, let thing = things(scene).first(where: { $0.id == id }) else { return }
        lifting.paint(thing, scene, in: context)
    }

    func follow(_ before: HighlightScene, at places: [HighlightPlace?]) { keepUp(from: before, at: places) }

    /// What another one going holds up of what this one points at stays up.
    func keepUp(from before: HighlightScene, at places: [HighlightPlace?]) {
        if let look = before.shown.look as? any RaisingLook { lifting.follow(look.things(before), of: look.lifting, at: places) }
    }
}

/// What is up off the board now, and how it is drawn there: what Lift is, and what Pointer's tap does. A style says when each thing began to
/// come up; how high each is, how big, how lit and what it casts all follow (`LiftStyle`).
@MainActor
final class Lifting {
    private var kept: (scene: Int, things: [Lifted])?
    /// What another highlight held up as this one took over from it, how high, and what this one passed on to the next.
    private var held: [ShapeID: (area: LiftedArea, height: CGFloat)] = [:]
    private var passed: Set<ShapeID> = []
    /// What is asked of a shape once, for as long as the board is as it was.
    private var known: [ShapeID: About] = [:]
    private let shadows = SoftShadow()

    private struct About {
        let revision: Int
        let isDark: Bool
        let hasArrows: Bool
        /// World units.
        let radius: CGFloat
        /// The color most of it is, and whether that is one, and no gray.
        let paper: RGB?
        let isColored: Bool
    }

    // MARK: What is up

    /// Takes over of what another holds up (`things`) what `places` point at: it stays up, and only what of it is meant changes.
    func follow(_ things: [Lifted], of before: Lifting, at places: [HighlightPlace?]) {
        for thing in things where thing.opacity >= 1 {
            guard places.contains(where: { $0?.shape == thing.id }) else { continue }
            let area = if case .card(let card) = thing.form { card.area } else { LiftedArea.whole }
            held[thing.id] = (area, thing.height)
            before.passed.insert(thing.id)
        }
        before.kept = nil
    }

    /// The shapes up at this moment, in the order they come up: `began` says how long ago each began to, of the shapes as they are listed, each
    /// with its targets.
    func things(_ scene: HighlightScene, began: ([(shape: ShapeID, targets: [Int])]) -> [Double]) -> [Lifted] {
        if let kept, kept.scene == scene.id { return kept.things }
        let shapes = Self.shapes(scene), clock = scene.clock, since = began(shapes)
        let shows = clock.isReduced ? ramp(clock.since, 0, LiftStyle.fades, .inOut) * (1 - ramp(clock.left, 0, LiftStyle.fades, .inOut)) : 1
        let things = zip(shapes, since).compactMap { shape, since -> Lifted? in
            guard !passed.contains(shape.shape), let record = scene.editor.document[shape.shape] else { return nil }
            let before = clock.isReduced ? nil : held[shape.shape]
            let height = clock.isReduced ? (shows > 0 ? 1 : 0) : Self.height(since, from: before?.height, taken: clock.age) * LiftStyle.fall(clock.left)
            guard height > LiftStyle.least, let form = form(of: record, shape.targets.compactMap { scene.places[$0] }, scene) else { return nil }
            return Lifted(record: record, targets: shape.targets.compactMap { index in scene.places[index].map { (index, $0) } }, height: height,
                          opacity: shows, since: since, before: before?.area, form: form)
        }
        kept = (scene.id, things)
        return things
    }

    /// How high something is `since` it began to come up. One that was up already (`from`), when this took it over `taken` ago, stays up and
    /// nods; one that was on its way down goes on down until it comes up again.
    private static func height(_ since: Double, from: CGFloat?, taken: Double) -> CGFloat {
        let jump = LiftStyle.rise(since)
        guard let from else { return jump }
        return from > 0.9 ? 1 + LiftStyle.nods * max(0, jump - 1) : max(jump, from * LiftStyle.fall(taken))
    }

    /// The shapes pointed at, each with its targets, as they come one after the other: down each column and then the next.
    static func shapes(_ scene: HighlightScene) -> [(shape: ShapeID, targets: [Int])] {
        var shapes: [(shape: ShapeID, at: CGPoint, targets: [Int])] = []
        for (index, place) in scene.places.enumerated() {
            guard let place else { continue }
            if let at = shapes.firstIndex(where: { $0.shape == place.shape }) { shapes[at].targets.append(index) }
            else { shapes.append((place.shape, place.view.origin, [index])) }
        }
        return shapes.sorted { ($0.at.x, $0.at.y) < ($1.at.x, $1.at.y) }.map { ($0.shape, $0.targets) }
    }

    private func form(of record: AnyShapeRecord, _ places: [HighlightPlace], _ scene: HighlightScene) -> Lifted.Form? {
        guard let place = places.first else { return nil }
        if case .line(let strokes) = place.form { return .line(line(strokes, of: record.id, scene.editor)) }
        return .card(card(record, places, scene))
    }

    /// A card as it is held up, whatever its height.
    func card(_ record: AnyShapeRecord, _ places: [HighlightPlace], _ scene: HighlightScene) -> LiftedCard {
        let editor = scene.editor, about = about(record, scene), camera = editor.camera, zoom = camera.zoom
        var bands: [CGRect] = [], isWhole = scene.editor.drawsSkeleton(of: record.id)
        for place in places {
            guard let meant = place.bands else {
                isWhole = true
                continue
            }
            let isWords = if case .words = place.form { true } else { false }
            bands += isWords ? meant.map { $0.insetBy(dx: -LiftStyle.aroundWords.width, dy: -LiftStyle.aroundWords.height) } : meant
        }
        return LiftedCard(camera.toView(places[0].card), out: max(LiftStyle.grows, about.hasArrows ? LiftStyle.growsOverHeads * zoom : 0), radius: about.radius * zoom,
                          isRegion: editor.registry.isContainer(record), area: isWhole ? .whole : .bands(bands), camera: camera)
    }

    private func line(_ strokes: ShapeStrokes, of id: ShapeID, _ editor: CanvasEditor) -> LiftedLine {
        guard !editor.drawsSkeleton(of: id) || editor.shapeContext.geometry(of: id)?.labelLead != nil, let words = editor.wordsPill(on: id) else {
            return LiftedLine(strokes: strokes, pill: nil, zoom: editor.camera.zoom)
        }
        return LiftedLine(strokes: strokes, pill: words, zoom: editor.camera.zoom)
    }

    private func about(_ record: AnyShapeRecord, _ scene: HighlightScene) -> About {
        let editor = scene.editor
        if let known = known[record.id], known.revision == editor.revision, known.isDark == scene.isDark { return known }
        let paper = editor.shapeContext.geometry(of: record.id).flatMap { editor.paper(of: record.id, in: $0.bounds) }
        let color = paper.map { max($0.red, $0.green, $0.blue) - min($0.red, $0.green, $0.blue) } ?? 0
        let about = About(revision: editor.revision, isDark: scene.isDark, hasArrows: editor.hasArrows(record.id), radius: editor.cornerRadius(of: record),
                          paper: paper, isColored: color > 0.1)
        known[record.id] = about
        return about
    }

    // MARK: Off the board

    func raised(_ things: [Lifted]) -> [RaisedShape] {
        things.map { thing in
            switch thing.form {
            case .card(let card):
                return RaisedShape(thing.id, through: card.transform(thing.height), settled: card.worldRect(1), risen: min(thing.height, 1), opacity: thing.opacity)
            case .line(let line):
                let bounds = line.pill ?? .zero
                return RaisedShape(thing.id, through: line.pillTransform(thing.height), settled: bounds, risen: min(thing.height, 1),
                                   part: line.pill.map(LiftedLine.rounded) ?? CGMutablePath(), opacity: thing.opacity)
            }
        }
    }

    func drawShadows(of things: [Lifted], _ scene: HighlightScene, in context: OverlayContext) {
        let cg = context.cg
        for thing in things {
            let height = thing.height, on = min(height / LiftStyle.shaded, 1) * thing.opacity
            inView(scene, cg) {
                switch thing.form {
                case .card(let card):
                    let rect = card.rect(height), small = min(1, sqrt(min(rect.width, rect.height) / LiftStyle.small))
                    for shade in LiftStyle.shades(isDark: scene.isDark) {
                        let more = shade.spread * small * min(height, 1.2), radius = max(0, card.radius * card.scale(height) + more)
                        let size = CGSize(width: max(rect.width + 2 * more, 0), height: max(rect.height + 2 * more, 0)), round = min(radius, size.width / 2, size.height / 2)
                        shadows.draw(CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: round, cornerHeight: round, transform: nil),
                                     blur: (shade.blur.0 + shade.blur.1 * height) * small,
                                     offset: CGSize(width: rect.minX - more, height: rect.minY - more + (shade.down.0 + shade.down.1 * height) * small),
                                     strength: shade.strength * on, in: cg)
                    }
                case .line(let line):
                    let own = line.strokes.width * scene.zoom, small = min(max(sqrt(own / LiftStyle.usualLine), LiftStyle.smallestLine), 1)
                    // From its own corner, so it is the same line as the view pans.
                    let path = line.path(height), corner = path.boundingBoxOfPath.origin, at = scene.editor.camera.toView(corner)
                    for shade in LiftStyle.lineShades(isDark: scene.isDark) {
                        var place = CGAffineTransform(scaleX: scene.zoom, y: scene.zoom).translatedBy(x: -corner.x, y: -corner.y)
                        let whole = CGMutablePath(), more = shade.spread * small
                        whole.addPath(path.copy(strokingWithWidth: line.width(height) + 2 * more / scene.zoom, lineCap: .round, lineJoin: .round, miterLimit: 10))
                        if let pill = line.pill {
                            let raised = pill.applying(line.pillTransform(height)).offsetBy(dx: 0, dy: line.up(height))
                            whole.addPath(LiftedLine.rounded(raised.insetBy(dx: -more / scene.zoom, dy: -more / scene.zoom)))
                        }
                        guard let cast = whole.copy(using: &place) else { continue }
                        shadows.draw(cast, blur: (shade.blur.0 + shade.blur.1 * height) * small,
                                     offset: CGSize(width: at.x, height: at.y + shade.down.0 + shade.down.1 * height), strength: shade.strength * on, in: cg)
                    }
                }
            }
        }
    }

    /// An arrow's line, its heads and the ground of its words, under those.
    func drawUnder(_ thing: Lifted, _ scene: HighlightScene, in context: OverlayContext) {
        guard case .line(let line) = thing.form else { return }
        let cg = context.cg, height = thing.height, zoom = scene.zoom, path = line.path(height), canvas = Swatch.canvas[dark: scene.isDark].cgColor
        let gap = LiftStyle.lineGap * min(height, 1) / zoom, up = line.up(height)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        func stroke(_ width: CGFloat, _ color: CGColor) {
            cg.saveGState()
            cg.translateBy(x: 0, y: -up)
            cg.setLineWidth(width)
            cg.setStrokeColor(color)
            cg.addPath(path)
            cg.strokePath()
            cg.restoreGState()
        }
        // What it passes over stops short of it: other lines, but no card.
        cg.saveGState()
        let around = path.boundingBoxOfPath.insetBy(dx: -line.width(height) - gap, dy: -line.width(height) - gap)
        for record in scene.editor.paintOrder(in: around) where !scene.editor.registry.isContainer(record) {
            guard let geometry = context.shapes.geometry(of: record.id), geometry.isClosed, geometry.bounds.intersects(around) else { continue }
            cg.addRect(around.insetBy(dx: -10, dy: -10))
            cg.addRect(geometry.bounds)
            cg.clip(using: .evenOdd)
        }
        stroke(line.width(height) + 2 * gap, canvas)
        cg.restoreGState()
        stroke(line.width(height), LiftStyle.lineColor[dark: scene.isDark].cgColor)
        guard let pill = line.pill else { return }
        let raised = pill.applying(line.pillTransform(height))
        cg.setFillColor(canvas)
        cg.addPath(LiftedLine.rounded(raised.insetBy(dx: -gap, dy: -gap)))
        cg.fillPath()
    }

    // MARK: Its face

    /// The light on a card's face, where it is painted: on all of it, or on the rows meant, the rest of it quiet.
    func paint(_ thing: Lifted, _ scene: HighlightScene, in context: OverlayContext) {
        guard case .card(let card) = thing.form, let bounds = context.shapes.geometry(of: thing.id)?.bounds,
              let outline = scene.editor.registry.indicatorPath(of: thing.record, in: context.shapes) else { return }
        let cg = context.cg, about = about(thing.record, scene), on = min(thing.height, 1), shifted = thing.before == nil ? 1 : ramp(thing.since, 0, LiftStyle.shifts)
        // White paper is as light as it gets, and the cards on a frame of it would lose their edges.
        let light = card.isRegion && !scene.isDark ? 0 : (about.isColored ? LiftStyle.lightOnColor : LiftStyle.light) * on
        let (areas, quiet) = lit(card, from: thing.before, shifted, bounds: bounds, outline: outline)
        if light >= 0.5 {
            cg.saveGState()
            // A band goes a little past its words, and never past the card.
            if card.area != .whole || shifted < 1 {
                cg.addPath(outline)
                cg.clip()
            }
            cg.setBlendMode(.plusLighter)
            cg.setFillColor(RGB(white: Double(light.rounded() / 255)).cgColor)
            // As one: bands that meet are lit once where they do.
            for area in areas { cg.addPath(area) }
            cg.fillPath()
            cg.restoreGState()
        }
        guard quiet > 0.01, let paper = about.paper else { return }
        let inset = 1 / scene.zoom, round = max(about.radius - inset, 0), inside = bounds.insetBy(dx: inset, dy: inset)
        guard inside.width > 2 * round, inside.height > 2 * round else { return }
        cg.addPath(outline)
        cg.clip()
        for area in areas {
            cg.addRect(bounds.insetBy(dx: -20, dy: -20))
            cg.addPath(area)
            cg.clip(using: .evenOdd)
        }
        cg.setFillColor(paper.cgColor.copy(alpha: LiftStyle.quiet * quiet * on) ?? paper.cgColor)
        cg.addPath(CGPath(roundedRect: inside, cornerWidth: round, cornerHeight: round, transform: nil))
        cg.fillPath()
    }

    /// The parts of a card that are lit, and how quiet the rest is: going over from what was meant of it before.
    private func lit(_ card: LiftedCard, from before: LiftedArea?, _ part: CGFloat, bounds: CGRect, outline: CGPath) -> ([CGPath], quiet: CGFloat) {
        func band(_ rect: CGRect, round: CGFloat = LiftStyle.bandRadius) -> CGPath {
            let round = min(round, rect.width / 2, rect.height / 2)
            return CGPath(roundedRect: rect, cornerWidth: round, cornerHeight: round, transform: nil)
        }
        func rects(_ area: LiftedArea) -> [CGRect] { if case .bands(let bands) = area { bands } else { [bounds] } }
        func quiet(_ area: LiftedArea) -> CGFloat { area == .whole ? 0 : 1 }
        if let before, part < 1, before != card.area, let from = rects(before).first, let to = rects(card.area).first, rects(before).count == 1, rects(card.area).count == 1 {
            let radius = card.radius / card.zoom
            let rect = CGRect(x: mix(from.minX, to.minX, part), y: mix(from.minY, to.minY, part), width: mix(from.width, to.width, part), height: mix(from.height, to.height, part))
            return ([band(rect, round: mix(before == .whole ? radius : LiftStyle.bandRadius, card.area == .whole ? radius : LiftStyle.bandRadius, part))],
                    mix(quiet(before), quiet(card.area), part))
        }
        if case .bands(let bands) = card.area { return (bands.map { band($0) }, 1) }
        return ([outline], 0)
    }

    // MARK: The minimap

    func draw(_ things: [Lifted], _ scene: HighlightScene, in minimap: MinimapContext) {
        let cg = minimap.cg, mark = LiftStyle.mapMark[dark: scene.isDark].cgColor, ground = minimap.ground.cgColor
        for thing in things {
            cg.saveGState()
            cg.setAlpha(min(thing.height, 1) * thing.opacity)
            switch thing.form {
            case .line(let line):
                minimap.stroke(line.strokes.line, width: LiftStyle.mapStroke, color: mark, halo: ground)
            case .card(let card):
                let rect = minimap.toMinimap(thing.targets[0].place.card).insetBy(dx: -LiftStyle.mapGrows * thing.height, dy: -LiftStyle.mapGrows * thing.height)
                cg.setFillColor(ground)
                cg.fill(rect.insetBy(dx: -LiftStyle.mapLine, dy: -LiftStyle.mapLine))
                if card.isRegion {
                    cg.setStrokeColor(mark)
                    cg.setLineWidth(LiftStyle.mapLine)
                    cg.stroke(rect)
                } else {
                    cg.setFillColor(mark)
                    cg.fill(rect)
                }
            }
            cg.restoreGState()
        }
    }

    /// Runs `body` in view points.
    private func inView(_ scene: HighlightScene, _ cg: CGContext, _ body: () -> Void) {
        let camera = scene.editor.camera
        cg.saveGState()
        cg.translateBy(x: camera.origin.x, y: camera.origin.y)
        cg.scaleBy(x: 1 / camera.zoom, y: 1 / camera.zoom)
        body()
        cg.restoreGState()
    }
}

extension LiftedCard {
    /// Where it is at a height, in world units.
    func worldRect(_ height: CGFloat) -> CGRect { worldView.applying(transform(height)) }
}

extension CanvasEditor {
    /// Whether an arrow on the board shown ends at a shape.
    func hasArrows(_ id: ShapeID) -> Bool {
        let shapes = shapeContext
        return topology?.edges(of: id).contains { edge in
            edge.carrier != id && document[edge.carrier] != nil && shapes.geometry(of: edge.carrier)?.isClosed == false
        } ?? false
    }

    /// The pill an arrow's words are in, in world units: one that leads them, or, where they stand in the line's gap, the gap less its room.
    /// Nil for an arrow that says nothing.
    func wordsPill(on arrow: ShapeID) -> CGRect? {
        guard let geometry = shapeContext.geometry(of: arrow), let label = geometry.label, label.width > 0, label.height > 0 else { return nil }
        guard let lead = geometry.labelLead else { return label.insetBy(dx: min(4, label.width / 4), dy: min(3.5, label.height / 4)) }
        let room = lead.minX - label.minX
        return label.maxX - lead.maxX > room + 1 ? label.insetBy(dx: room, dy: min(3.5, label.height / 4)) : lead
    }
}

extension MinimapContext {
    /// Strokes a line of the board's on the minimap, with a ring of `halo` a point wide round it.
    func stroke(_ line: CGPath, width: CGFloat, color: CGColor, halo: CGColor) {
        let points = LineSamples(line, every: 4 / scale).points.map(toMinimap)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        for (width, color) in [(width + 2, halo), (width, color)] {
            cg.setStrokeColor(color)
            cg.setLineWidth(width)
            cg.addLines(between: points)
            cg.strokePath()
        }
    }
}
