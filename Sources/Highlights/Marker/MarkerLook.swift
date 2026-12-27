import AppKit
import Canvas
import CoreGraphics
import Foundation
import Geometry
import Neighbors
import Palette

/// The marker: someone took a highlighter to the board and circled it for you. One pen: a card gets a loop round it and its name, a row or
/// words a swipe, an arrow a stroke along its line.
///
/// The ink lies on the board, under the cards, names, labels and lines (`OverlaySpace.floor`), so it crosses nobody's words, however close
/// they stand. Over a card's own words it is multiplied, where the card is painted (`ShapePaint`), so they stay black.
@MainActor
final class MarkerLook: HighlightLook {
    let leaves = MarkerStyle.leaves

    /// One target's ink, in view points from its corner: worked out once for a size, then only moved with its shape.
    private struct Mark {
        struct Stroke {
            let line: PenLine
            let tip: PenTip
            /// Milliseconds after the mark's start.
            let from: Double
            let time: Double
        }

        enum Form {
            case loop, swipes
            case along(ShapeStrokes)
        }

        let form: Form
        let place: HighlightPlace
        let strokes: [Stroke]
        /// World units.
        let corner: CGPoint
        /// The shape whose floor it lies on; nil for the board's.
        let floor: ShapeID?
        /// Those it lies across besides, each painted over that one.
        let crossed: Set<ShapeID>
        let start: Double
        /// Until its last stroke is drawn.
        let time: Double
    }

    private var planned: (scene: Int, marks: [Mark?])?
    private var loops: [LoopKey: PenLine] = [:]
    private var papers: [ShapeID: (revision: Int, isDark: Bool, paper: RGB?)] = [:]
    private static let lead = small()

    // MARK: When

    func settles(_ scene: HighlightScene) -> Double {
        if scene.clock.isReduced { return MarkerStyle.fades }
        guard let last = marks(scene).compactMap({ $0 }).last else { return 180 }
        return last.start + max(last.time * 0.7 + MarkerStyle.dries, last.time + 200)
    }

    /// What it leads to comes when the loop has nearly closed: first this, then where it goes.
    func lights(_ scene: HighlightScene) -> Double {
        scene.clock.isReduced ? 0 : marks(scene).compactMap { $0 }.last.map { $0.start + $0.time * 0.75 } ?? 0
    }

    /// Each target's mark with its moment: one after the other, each quicker the more there are; nil for one out of the view.
    private func marks(_ scene: HighlightScene) -> [Mark?] {
        if let planned, planned.scene == scene.id { return planned.marks }
        let count = scene.places.count, step = MarkerStyle.step(count), most = count > 1 ? max(step * 1.4, MarkerStyle.shortest) : .infinity
        let first = -min(MarkerStyle.lead, scene.clock.travel * MarkerStyle.leadPart)
        let marks = scene.places.enumerated().map { index, place -> Mark? in
            guard let place, place.isInView else { return nil }
            return mark(place, scene, start: first + step * Double(index), most: most)
        }
        planned = (scene.id, marks)
        return marks
    }

    // MARK: Where the pen goes

    private struct LoopKey: Hashable {
        let shape: ShapeID
        let box: LoopedBox
        let tip: PenTip
    }

    private func mark(_ place: HighlightPlace, _ scene: HighlightScene, start: Double, most: Double) -> Mark {
        let zoom = scene.zoom
        func mark(_ form: Mark.Form, _ strokes: [Mark.Stroke], corner: CGPoint) -> Mark {
            let ink = strokes.reduce(CGRect.null) { $0.union($1.line.bounds.insetBy(dx: -$1.tip.long, dy: -$1.tip.long)) }
            let area = CGRect(x: corner.x + ink.minX / zoom, y: corner.y + ink.minY / zoom, width: ink.width / zoom, height: ink.height / zoom)
            return Mark(form: form, place: place, strokes: strokes, corner: corner, floor: scene.editor.shapeContext.container(of: place.shape),
                        crossed: ink.isNull ? [] : crossed(by: place.shape, in: area.union(place.thing), scene.editor), start: start,
                        time: strokes.last.map { $0.from + $0.time } ?? 0)
        }
        switch place.form {
        case .card:
            let (line, tip) = loop(place, scene)
            return mark(.loop, [.init(line: line, tip: tip, from: 0, time: min(MarkerStyle.time(line.length, in: MarkerStyle.loop), most))], corner: place.card.origin)
        case .row:
            let size = place.view.size
            // A degree off level, and past the card on both sides: a row the app marks stops at the card's edge.
            let line = PenLine.swipe(from: CGPoint(x: -11 * zoom, y: size.height / 2 + 1.1), to: CGPoint(x: size.width + 17 * zoom, y: size.height / 2 - 0.9))
            return mark(.swipes, [.init(line: line, tip: MarkerStyle.rowTip(size.height), from: 0, time: min(MarkerStyle.swipe, most))], corner: place.thing.origin)
        case .words(let lines):
            // A line after the other, as they are read.
            var from: Double = 0
            let strokes = lines.map { line -> Mark.Stroke in
                let box = CGRect(x: (line.minX - place.thing.minX) * zoom, y: (line.minY - place.thing.minY) * zoom, width: line.width * zoom, height: line.height * zoom)
                let pen = PenLine.swipe(from: CGPoint(x: box.minX - 3 * zoom, y: box.midY + 0.7), to: CGPoint(x: box.maxX + 5 * zoom, y: box.midY - 0.5), arc: 0.6)
                let time = min(max(Double(pen.length) * 0.9, MarkerStyle.words.lowerBound), MarkerStyle.words.upperBound, most)
                defer { from += time * 0.9 }
                return .init(line: pen, tip: MarkerStyle.rowTip(box.height * 1.1), from: from, time: time)
            }
            return mark(.swipes, strokes, corner: place.thing.origin)
        case .line(let strokes):
            let wide = min(max(strokes.width * zoom * MarkerStyle.alongWidth, MarkerStyle.along.lowerBound), MarkerStyle.along.upperBound)
            let points = LineSamples(strokes.line, every: max(3 / zoom, 1)).points.map { CGPoint(x: ($0.x - place.thing.minX) * zoom, y: ($0.y - place.thing.minY) * zoom) }
            let line = PenLine.along(points, past: MarkerStyle.past, drift: 0.9 * wide / 14)
            return mark(.along(strokes), line.map { [.init(line: $0, tip: MarkerStyle.alongTip(wide), from: 0,
                                                           time: min(MarkerStyle.time($0.length, in: MarkerStyle.arrow), most))] } ?? [], corner: place.thing.origin)
        }
    }

    /// The regions a target stands over without being in them: an arrow is in none, and a card may lie on one. Each is painted over the ink
    /// on what is under it, so the ink lies on it too.
    private func crossed(by id: ShapeID, in area: CGRect, _ editor: CanvasEditor) -> Set<ShapeID> {
        let around = Set(editor.shapeContext.containers(of: id))
        var crossed: Set<ShapeID> = []
        for record in editor.paintOrder(in: area) {
            if record.id == id { return crossed }
            guard editor.registry.isContainer(record) else { continue }
            if around.contains(record.id) { crossed = [] } else { crossed.insert(record.id) }
        }
        return []
    }

    private func loop(_ place: HighlightPlace, _ scene: HighlightScene) -> (PenLine, PenTip) {
        let editor = scene.editor, zoom = scene.zoom, size = place.cardView.size, name = editor.nameOver(place.shape, place.card)
        let scale = min(max(sqrt(min(size.width, size.height + name.height) / 105), MarkerStyle.finest), 1)
        let tip = MarkerStyle.tip.scaled(scale * (scene.isDark ? 1 : MarkerStyle.onLight))
        let corner = (editor.document[place.shape].map(editor.cornerRadius(of:)) ?? 0) * zoom
        // A name in a pill over a card has round ends; one in a tab on the card's edge, the card's corner.
        let named = name.height > 12 * zoom ? min(9 * zoom, name.height / 2) : corner
        func even(_ value: CGFloat) -> CGFloat { (value * 10).rounded() / 10 }
        let box = LoopedBox(size: CGSize(width: even(size.width), height: even(size.height)), nameHeight: even(name.height), nameWidth: even(name.width),
                            round: [corner, named, corner, corner].map(even), rooms: rooms(place, name, editor).map { $0.rounded() })
        let key = LoopKey(shape: place.shape, box: box, tip: tip)
        if let kept = loops[key] { return (kept, tip) }
        let line = PenLine.loop(round: box, tip, scale: scale, seed: "\(place.shape)")
        // A pinch makes one for each size it goes through.
        if loops.count > 60 { loops.removeAll() }
        loops[key] = line
        return (line, tip)
    }

    /// The room round a card and its name, each way (top, right, bottom, left), before the next thing or its name.
    private func rooms(_ place: HighlightPlace, _ name: CGSize, _ editor: CanvasEditor) -> [CGFloat] {
        var free: [CGFloat] = [999, 999, 999, 999]
        let card = place.cardView, top = card.minY - name.height, near = MarkerStyle.near, context = editor.shapeContext
        let area = CGRect(x: card.minX, y: top, width: card.width, height: card.height + name.height).insetBy(dx: -40, dy: -40)
        let around = Set(context.containers(of: place.shape))
        for record in editor.paintOrder(in: editor.camera.toWorld(area)) where record.id != place.shape && !around.contains(record.id) {
            guard let geometry = context.geometry(of: record.id), geometry.isClosed, !geometry.isHidden, !geometry.bounds.isNull,
                  !context.containers(of: record.id).contains(place.shape) else { continue }
            let other = editor.camera.toView(geometry.bounds), otherTop = other.minY - editor.nameOver(record.id, geometry.bounds).height
            let isAcross = other.minX < card.maxX + near && other.maxX > card.minX - near, isAlong = otherTop < card.maxY + near && other.maxY > top - near
            if isAcross, other.maxY <= top + 2 { free[0] = min(free[0], top - other.maxY) }
            if isAcross, otherTop >= card.maxY - 2 { free[2] = min(free[2], otherTop - card.maxY) }
            if isAlong, other.minX >= card.maxX - 2 { free[1] = min(free[1], other.minX - card.maxX) }
            if isAlong, other.maxX <= card.minX + 2 { free[3] = min(free[3], card.minX - other.maxX) }
        }
        return free
    }

    // MARK: How far it has come

    /// How a stroke stands now: how far along the pen is, how dry the ink, and how it goes.
    private struct Now {
        /// 0 to 1 of the way.
        var to: CGFloat
        var dry: CGFloat
        var opacity: CGFloat
        /// A loop dries to a thread as it goes, bright till half way: faded whole, yellow over black goes through olive.
        var thin: CGFloat = 1
    }

    private func now(_ stroke: Mark.Stroke, of mark: Mark, _ clock: HighlightClock) -> Now? {
        let stays = clock.stays(leaves)
        if clock.isReduced {
            let opacity = stays * ramp(clock.since, 0, MarkerStyle.fades, .linear)
            return opacity > 0 ? Now(to: 1, dry: 1, opacity: opacity) : nil
        }
        let start = mark.start + stroke.from, to = stroke.line.reached(at: CGFloat((clock.since - start) / stroke.time))
        guard to > 0 else { return nil }
        var now = Now(to: to, dry: ramp(clock.since, start + stroke.time * 0.7, MarkerStyle.dries, .inOut), opacity: stays)
        if case .loop = mark.form {
            now.opacity = 1 - ramp(clock.left, leaves / 2, leaves / 2, .linear)
            now.thin = mix(0.12, 1, stays)
        }
        return now.opacity > 0 ? now : nil
    }

    // MARK: Ink on the board

    func drawOnFloor(_ scene: HighlightScene, in context: OverlayContext) {
        let cg = context.cg
        for mark in marks(scene) {
            guard let mark else { continue }
            cg.saveGState()
            defer { cg.restoreGState() }
            if mark.floor != context.floor {
                guard let floor = context.floor, mark.crossed.contains(floor), let region = context.shapes.shape(floor),
                      let outline = scene.editor.registry.indicatorPath(of: region, in: context.shapes) else { continue }
                cg.addPath(outline)
                cg.clip()
            }
            if case .along(let strokes) = mark.form {
                layAlong(mark, strokes, scene, in: context)
                continue
            }
            inView(mark, context) { cg in
                for stroke in mark.strokes {
                    guard let now = now(stroke, of: mark, scene.clock) else { continue }
                    let isLoop: Bool = if case .loop = mark.form { true } else { false }
                    let ink = isLoop ? MarkerStyle.outlined(isDark: scene.isDark, thin: now.thin) : MarkerStyle.ink(isDark: scene.isDark)
                    lay(stroke.line, stroke.tip.scaled(now.thin), ink, now, in: cg)
                }
            }
        }
    }

    /// Runs `body` in view points from a mark's corner.
    private func inView(_ mark: Mark, _ context: OverlayContext, _ body: (CGContext) -> Void) {
        let cg = context.cg
        cg.saveGState()
        cg.translateBy(x: mark.corner.x, y: mark.corner.y)
        cg.scaleBy(x: 1 / context.zoom, y: 1 / context.zoom)
        body(cg)
        cg.restoreGState()
    }

    /// Lays the ink: a line of deeper ink at its edge, its body, and deeper once more where the line lies on itself.
    private func lay(_ line: PenLine, _ tip: PenTip, _ ink: MarkerStyle.Ink, _ now: Now, in cg: CGContext) {
        let slim = tip.slimmer(by: ink.rim), inner = line.swept(slim, to: now.to)
        asOne(ink.alpha * now.opacity, isWhole: now.opacity >= 1, over: line.bounds.insetBy(dx: -tip.long, dy: -tip.long), in: cg) {
            fill(line.swept(tip, to: now.to), Self.edge(ink, now), in: cg)
            fill(inner, ink.dry.over(ink.wet, alpha: now.dry), in: cg)
            guard let twice = ink.twice, now.to > 0.7 else { return }
            cg.saveGState()
            cg.addPath(line.swept(slim, to: 0.3))
            cg.clip()
            cg.addPath(line.swept(slim, from: 0.7, to: now.to))
            cg.setFillColor(twice.color.cgColor.copy(alpha: twice.alpha) ?? twice.color.cgColor)
            cg.fillPath()
            cg.restoreGState()
        }
    }

    private static func edge(_ ink: MarkerStyle.Ink, _ now: Now) -> RGB {
        ink.isRimmed ? ink.edge : ink.edge.over(ink.edge.over(ink.wet, alpha: 0.3), alpha: now.dry)
    }

    private func fill(_ path: CGPath, _ color: RGB, in cg: CGContext) {
        cg.addPath(path)
        cg.setFillColor(color.cgColor)
        cg.fillPath()
    }

    /// Draws at an opacity: what fades as one thing, or its dark edge would show through the ink over it.
    private func asOne(_ alpha: CGFloat, isWhole: Bool, over rect: CGRect, in cg: CGContext, _ body: () -> Void) {
        cg.saveGState()
        cg.setAlpha(alpha)
        if !isWhole { cg.beginTransparencyLayer(in: rect, auxiliaryInfo: nil) }
        body()
        if !isWhole { cg.endTransparencyLayer() }
        cg.restoreGState()
    }

    // MARK: Ink along an arrow

    private func layAlong(_ mark: Mark, _ strokes: ShapeStrokes, _ scene: HighlightScene, in context: OverlayContext) {
        guard let stroke = mark.strokes.first, let now = now(stroke, of: mark, scene.clock) else { return }
        let cg = context.cg, zoom = context.zoom, ink = MarkerStyle.outlined(isDark: scene.isDark)
        if let words = plainWords(on: mark.place.shape, in: context) {
            // Words of the arrow's own stand in the line's gap on the canvas: white on yellow, nobody could read them.
            cg.addRect(CGRect(x: -1e6, y: -1e6, width: 2e6, height: 2e6))
            cg.addPath(CGPath(roundedRect: words, cornerWidth: min(4, words.height / 2, words.width / 2), cornerHeight: min(4, words.height / 2, words.width / 2), transform: nil))
            cg.clip(using: .evenOdd)
        }
        let bounds = CGRect(x: mark.corner.x, y: mark.corner.y, width: 0, height: 0)
            .union(mark.place.thing).insetBy(dx: -30 / zoom, dy: -30 / zoom)
        asOne(ink.alpha * now.opacity, isWhole: now.opacity >= 1, over: bounds, in: cg) {
            let heads = heads(strokes, now)
            func round(_ color: RGB, less: CGFloat) {
                cg.setStrokeColor(color.cgColor)
                cg.setLineCap(.round)
                cg.setLineJoin(.round)
                for head in heads {
                    cg.setLineWidth(max((strokes.width + 2 * MarkerStyle.round / zoom) * head.on - 2 * less / zoom, 0.1 / zoom))
                    cg.addPath(head.path)
                    cg.strokePath()
                }
            }
            let edge = Self.edge(ink, now), body = ink.dry.over(ink.wet, alpha: now.dry)
            inView(mark, context) { fill(stroke.line.swept(stroke.tip, to: now.to), edge, in: $0) }
            round(edge, less: 0)
            inView(mark, context) { fill(stroke.line.swept(stroke.tip.slimmer(by: ink.rim), to: now.to), body, in: $0) }
            round(body, less: ink.rim)
        }
    }

    /// What an arrow is drawn with at its ends, each with how much of its ink there is: it grows in as the pen passes.
    private func heads(_ strokes: ShapeStrokes, _ now: Now) -> [(path: CGPath, on: CGFloat)] {
        guard !strokes.ends.isEmpty, let start = strokes.line.startPoint else { return [] }
        let end = strokes.line.currentPoint
        return strokes.ends.subpaths.compactMap { path in
            guard let tip = path.startPoint else { return nil }
            let isAtStart = hypot(tip.x - start.x, tip.y - start.y) < hypot(tip.x - end.x, tip.y - end.y)
            let on = ramp(Double(now.to), isAtStart ? 0 : 0.94, 0.06)
            return on > 0 ? (path, on) : nil
        }
    }

    /// An arrow's own words in its line, without the pill that leads them, which has a ground of its own; nil for none.
    private func plainWords(on arrow: ShapeID, in context: OverlayContext) -> CGRect? {
        guard !context.drawsSkeleton(of: arrow), let geometry = context.shapes.geometry(of: arrow), let label = geometry.label else { return nil }
        guard let lead = geometry.labelLead else { return label }
        let words = CGRect(x: lead.maxX, y: label.minY, width: label.maxX - lead.maxX, height: label.height)
        return words.width > lead.minX - label.minX + 1 ? words : nil
    }

    // MARK: Ink over a card

    func painted(_ scene: HighlightScene) -> Set<ShapeID> {
        Set(marks(scene).lazy.compactMap { $0?.place.shape })
    }

    func paint(_ id: ShapeID, _ scene: HighlightScene, in context: OverlayContext) {
        for mark in marks(scene) {
            guard let mark, mark.place.shape == id else { continue }
            switch mark.form {
            case .loop: lighten(mark, scene, in: context)
            case .swipes: printOver(mark, scene, in: context)
            case .along(let strokes): blacken(mark, strokes, scene, in: context)
            }
        }
    }

    /// As the loop closes, the paper of what is in it goes lighter.
    private func lighten(_ mark: Mark, _ scene: HighlightScene, in context: OverlayContext) {
        guard let record = context.shapes.shape(mark.place.shape), !scene.editor.registry.isContainer(record),
              let outline = scene.editor.registry.indicatorPath(of: record, in: context.shapes) else { return }
        let clock = scene.clock, stays = clock.stays(leaves)
        let on = (clock.isReduced ? ramp(clock.since, 0, MarkerStyle.fades, .linear) : ramp(clock.since, mark.start + mark.time * 0.55, MarkerStyle.lightens)) * stays
        let paper = paper(of: mark.place, scene) ?? .white
        let color = CGFloat(max(paper.red, paper.green, paper.blue) - min(paper.red, paper.green, paper.blue)) * 255
        let levels = mix(MarkerStyle.lighter, MarkerStyle.lighterColored, min(color / 30, 1)) * on
        guard levels >= 0.5 else { return }
        let cg = context.cg
        cg.setBlendMode(.plusLighter)
        cg.setFillColor(RGB(white: Double(levels / 255)).cgColor)
        cg.addPath(outline)
        cg.fillPath()
    }

    /// The same swipe as on the board, over the card's own words.
    private func printOver(_ mark: Mark, _ scene: HighlightScene, in context: OverlayContext) {
        guard let record = context.shapes.shape(mark.place.shape), let outline = scene.editor.registry.indicatorPath(of: record, in: context.shapes) else { return }
        let cg = context.cg, isDarkPaper = (paper(of: mark.place, scene) ?? .white).luminance < 0.35
        cg.addPath(outline)
        cg.clip()
        inView(mark, context) { cg in
            for stroke in mark.strokes {
                guard let now = now(stroke, of: mark, scene.clock) else { continue }
                let ink = MarkerStyle.print, outer = stroke.line.swept(stroke.tip, to: now.to), bounds = stroke.line.bounds.insetBy(dx: -stroke.tip.long, dy: -stroke.tip.long)
                if isDarkPaper {
                    // Dark paper with light words on it is turned round first: ink darkens what it is laid on.
                    cg.saveGState()
                    cg.setBlendMode(.difference)
                    cg.setAlpha(now.opacity)
                    fill(outer, .white, in: cg)
                    cg.restoreGState()
                }
                cg.saveGState()
                cg.setBlendMode(.multiply)
                cg.setAlpha(ink.alpha * now.opacity)
                cg.beginTransparencyLayer(in: bounds, auxiliaryInfo: nil)
                fill(outer, Self.edge(ink, now), in: cg)
                fill(stroke.line.swept(stroke.tip.slimmer(by: ink.rim), to: now.to), ink.dry.over(ink.wet, alpha: now.dry), in: cg)
                cg.endTransparencyLayer()
                cg.restoreGState()
            }
        }
    }

    /// An arrow's own line in black over its ink, as far as the pen has come.
    private func blacken(_ mark: Mark, _ strokes: ShapeStrokes, _ scene: HighlightScene, in context: OverlayContext) {
        guard let stroke = mark.strokes.first, let now = now(stroke, of: mark, scene.clock) else { return }
        let cg = context.cg, zoom = context.zoom
        cg.setAlpha(now.opacity)
        cg.setStrokeColor(MarkerStyle.line[dark: scene.isDark].cgColor)
        cg.setLineWidth(max(strokes.width, MarkerStyle.thinnestLine / zoom))
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        cg.saveGState()
        var place = CGAffineTransform(translationX: mark.corner.x, y: mark.corner.y).scaledBy(x: 1 / zoom, y: 1 / zoom)
        if let laid = stroke.line.swept(stroke.tip, to: now.to).copy(using: &place) {
            cg.addPath(laid)
            cg.clip()
            cg.addPath(strokes.path)
            cg.strokePath()
        }
        cg.restoreGState()
        for head in heads(strokes, now) {
            cg.setAlpha(now.opacity * head.on)
            cg.addPath(head.path)
            cg.strokePath()
        }
    }

    /// The paper under a target, asked for once: it is a small picture of the shape.
    private func paper(of place: HighlightPlace, _ scene: HighlightScene) -> RGB? {
        let revision = scene.editor.revision
        if let kept = papers[place.shape], kept.revision == revision, kept.isDark == scene.isDark { return kept.paper }
        let paper = scene.editor.paper(of: place.shape, in: place.thing)
        papers[place.shape] = (revision, scene.isDark, paper)
        return paper
    }

    // MARK: Words

    func drawOver(_ scene: HighlightScene, in cg: CGContext) {
        let marks = marks(scene), clock = scene.clock
        guard scene.shown.words != nil, let mark = marks.lazy.compactMap({ $0 }).first else { return }
        // Once its own mark is done.
        let opacity = (clock.isReduced ? ramp(clock.since, 0, MarkerStyle.fades, .linear) : ramp(clock.since, mark.start + mark.time + 40, 160)) * clock.stays(leaves)
        let card = mark.place.cardView
        switch mark.form {
        case .along(let strokes):
            scene.sayAlong(mark.place, strokes, off: 12, opacity: opacity, in: cg)
        case .swipes:
            // Those for a swiped line stand under its card.
            let round = card.insetBy(dx: -6, dy: -6)
            scene.sayBeside(mark.place, { Self.spots($0, card: card, round: round, foot: card.maxY + 8 + $0.height / 2, start: card.minX + $0.width / 2) }, opacity: opacity, in: cg)
        case .loop:
            // On the loop's foot, a tag on a string, clear of the card.
            let ink = mark.strokes[0].line.bounds.offsetBy(dx: card.minX, dy: card.minY)
            scene.sayBeside(mark.place, { Self.spots($0, card: card, round: ink, foot: max(ink.maxY - 13, card.maxY + 5) + $0.height / 2, start: card.midX) }, opacity: opacity, in: cg)
        }
    }

    /// Where the words may stand, by their middle: at the foot, then under it, beside the card, and over its corner.
    private static func spots(_ size: CGSize, card: CGRect, round: CGRect, foot: CGFloat, start: CGFloat) -> [CGPoint] {
        [CGPoint(x: start, y: foot), CGPoint(x: round.minX + round.width * 0.14 + size.width / 2, y: foot), CGPoint(x: round.minX + round.width * 0.86 - size.width / 2, y: foot),
         CGPoint(x: card.midX, y: round.maxY + 6 + size.height / 2), CGPoint(x: round.maxX + size.width / 2 + 6, y: card.midY),
         CGPoint(x: round.minX - size.width / 2 - 6, y: card.midY), CGPoint(x: round.maxX - size.width / 2, y: round.minY - 2 - size.height / 2)]
    }

    // MARK: On the minimap

    func draw(_ scene: HighlightScene, in minimap: MinimapContext) {
        let clock = scene.clock, stays = clock.stays(leaves), cg = minimap.cg, marks = marks(scene), color = MarkerStyle.map[dark: scene.isDark]
        for (index, place) in scene.places.enumerated() {
            guard let place else { continue }
            let mark = marks[index], shown = ramp(clock.since, 0, MarkerStyle.fades, .linear)
            cg.saveGState()
            cg.setStrokeColor(color.cgColor)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            if case .line(let strokes) = place.form {
                cg.setAlpha(stays * (clock.isReduced || mark == nil ? shown : ramp(clock.since, -MarkerStyle.lead, 300)))
                cg.setLineWidth(2.5)
                cg.addLines(between: LineSamples(strokes.line, every: 4 / minimap.scale).points.map(minimap.toMinimap))
                cg.strokePath()
            } else {
                let on: CGFloat = clock.isReduced ? 1 : mark.map { settled(CGFloat((clock.since - $0.start) / $0.time)) } ?? shown
                let card = minimap.toMinimap(place.card)
                cg.setAlpha(stays * (clock.isReduced ? shown : 1))
                cg.setLineWidth(2)
                cg.translateBy(x: card.midX, y: card.midY)
                cg.rotate(by: -0.06)
                let across = card.width * 0.62 + 2.5, along = card.height * 0.62 + 2.5
                if on > 0 {
                    cg.addLines(between: (0...48).map { step in
                        let angle = -0.9 - CGFloat(step) / 48 * 2 * .pi * on
                        return CGPoint(x: across * cos(angle), y: along * sin(angle))
                    })
                    cg.strokePath()
                }
            }
            cg.restoreGState()
        }
    }

    // MARK: At the view's edge

    func label(_ name: String, for view: CGRect?, in editor: CanvasEditor, clearOf occupied: inout [CGRect]) -> EdgeLabel {
        .pill(name, lead: .drawn { self.drawLead(in: $0) }, for: view, in: editor, clearOf: &occupied) { _, touch in
            EdgePill.Look(fill: HighlightsStyle.labelFill(touch), ink: .white)
        }
    }

    /// The same loop, eleven points wide, before the name.
    private func drawLead(in cg: CGContext) {
        fill(Self.lead.swept(PenTip(long: 2.3, short: 1.1, round: 0.5, held: -0.66, slow: 0.1)), MarkerStyle.ink(isDark: true).dry, in: cg)
    }

    private static func small() -> PenLine {
        PenLine((0...80).map { step in
            let u = CGFloat(step) / 80, angle = -0.9 - u * 1.1 * 2 * .pi, out = 1 + 0.16 * settled((u - 0.86) / 0.14) + 0.1 * settled((0.1 - u) / 0.1)
            return CGPoint(x: 4.7 * out * cos(angle), y: 3.5 * out * sin(angle) - 0.47 * cos(angle))
        }, count: 80)
    }
}
