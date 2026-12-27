import AppKit
import Canvas
import CoreGraphics
import Geometry
import Neighbors
import Palette

/// The pointer at the view's edge, for something out of the view: where the way there leaves it, turned that way, with the thing's name behind
/// it. It covers no words here either: as it comes it goes along the edge to the nearest free place, turning as it goes, so it always points
/// straight at the thing. From then on it keeps that far along as the view moves, round the corners too: one that looked for the best place
/// each time hopped between two of them.
@MainActor
struct PointerEdge {
    let tip: CGPoint
    /// How far along the edge it is from where the way there leaves the view, clockwise.
    let along: CGFloat
    /// The way to the thing, radians.
    let angle: CGFloat
    let dart: CGRect
    let pill: CGRect
    private let name: TextLine

    /// What of the edge it takes, for the next to keep clear of.
    var takes: [CGRect] { [dart, pill].map { $0.insetBy(dx: -3, dy: -3) } }

    /// For the thing at `rect` (view points), clear of `occupied`; as far along as it was (`kept`), but for what that is in the way of.
    init(_ name: String, for rect: CGRect, in editor: CanvasEditor, clearOf occupied: [CGRect], keeping kept: CGFloat? = nil) {
        let line = TextLine(name, PointerStyle.edgeFont, NSColor(PointerStyle.edgeInk), most: PointerStyle.edgeName)
        let view = editor.clearView.rect, inner = view.insetBy(dx: PointerStyle.inset, dy: PointerStyle.inset), half = PointerStyle.half, long = PointerStyle.long
        let size = CGSize(width: ceil(line.width) + PointerStyle.padding * 2, height: PointerStyle.cap * 2)
        let round = EdgeRound(inner, corner: half), leaves = round.leaves(toward: rect.center)

        func within(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { max(low, min(high, value)) }
        /// It `along` the edge from there.
        func at(_ along: CGFloat) -> (tip: CGPoint, angle: CGFloat, dart: CGRect, pill: CGRect) {
            let tip = round.point(leaves + along)
            let angle = (rect.center - tip).angle, ahead = CGPoint(angle: angle), across = ahead.perpendicular * half, wings = tip - ahead * long
            let dart = [wings + across, wings - across].reduce(CGRect(origin: tip, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
            // The name is level with the dart, on its tail's side; where that points up or down, behind it.
            let isLevel = abs(ahead.x) > 0.4
            let x = isLevel ? (ahead.x < 0 ? dart.maxX - 1 : dart.minX + 1 - size.width) : within(dart.midX - size.width / 2, inner.minX, inner.maxX - size.width)
            let y = isLevel ? dart.midY - size.height / 2 : ahead.y > 0 ? dart.minY - size.height + 1 : dart.maxY - 1
            return (tip, angle, dart, CGRect(origin: CGPoint(x: x, y: y), size: size))
        }
        // As it comes, along the side it is on; afterward from where it is, for as little as it has to.
        let places = stride(from: -PointerStyle.edgeSlides, through: PointerStyle.edgeSlides, by: 5).map { (kept ?? 0) + $0 }
            .filter { kept != nil || round.isOneSide(leaves, leaves + $0) }.map { (along: $0, place: at($0)) }
        // Far out there is nothing to read under it, and no free place among hundreds.
        let around = kept != nil || editor.drawsSkeletons ? Surroundings()
            : editor.surroundings(in: places.reduce(CGRect.null) { $0.union($1.place.dart).union($1.place.pill) }.insetBy(dx: -14, dy: -14), lines: 6)
        let things = (around.labels.map { $0.rect.insetBy(dx: -1, dy: -1) } + around.names.map { $0.rect.insetBy(dx: -2, dy: -2) } + around.cards.map { $0.rect.insetBy(dx: -3, dy: -3) }
            + occupied).map { (rect: $0.insetBy(dx: -PointerStyle.edgeClear, dy: -PointerStyle.edgeClear), weight: CGFloat(20)) }
        func cost(_ box: CGRect) -> CGFloat {
            let near = box.insetBy(dx: -5, dy: -5)
            return (inner.insetBy(dx: -1, dy: -1).contains(box) ? 0 : PointerStyle.outOfView) + things.cost(of: box)
                + around.lines.reduce(0) { $0 + (near.contains($1.at) ? 3 : 0) }
        }
        var best = (along: kept ?? 0, place: at(kept ?? 0), cost: CGFloat.infinity)
        for (along, place) in places {
            let cost = abs(along - (kept ?? 0)) * 0.4 + cost(place.dart) + cost(place.pill)
            if cost < best.cost { best = (along, place, cost) }
        }
        along = best.along
        (tip, angle, dart, pill) = best.place
        self.name = line
    }

    func draw(_ scene: HighlightScene, _ touch: EdgeLabel.Touch, with ink: PointerDart, in cg: CGContext) {
        let clock = scene.clock, isDark = scene.isDark, fill = PointerStyle.edgeFill(touch, isDark: isDark), high = PointerStyle.edgeHigh
        let on = clock.isReduced ? ramp(clock.since, 0, PointerStyle.fades, .linear) : settled(CGFloat(clock.since / PointerStyle.back))
        let shown = on * (1 - ramp(clock.left, 0, PointerStyle.fades, .linear)), from = CGPoint(angle: angle) * (clock.isReduced ? 0 : (1 - shown) * -PointerStyle.edgeComes)
        cg.translateBy(x: from.x, y: from.y)
        ink.layered(min(shown * 1.5, 1), in: dart.union(pill).insetBy(dx: -40, dy: -40), cg) {
            ink.drawPill(pill, fill, isYellow: true, high: high, isDark: isDark, in: cg)
            name.draw(at: pill.minX + PointerStyle.padding, middle: pill.midY)
            cg.translateBy(x: tip.x, y: tip.y)
            ink.drawDart(turned: angle + .pi, fill: fill, high: high, isDark: isDark, in: cg)
        }
    }
}

/// The way round a view's edge, as one length: clockwise from its top left corner.
struct EdgeRound {
    private let rect: CGRect
    /// How far from a corner a point on a side stays.
    private let corner: CGFloat
    private var ends: [CGFloat] { [rect.width, rect.width + rect.height, 2 * rect.width + rect.height, 2 * (rect.width + rect.height)] }

    init(_ rect: CGRect, corner: CGFloat) {
        self.rect = rect
        self.corner = corner
    }

    /// Where a straight way from the middle to `point` crosses it.
    func leaves(toward point: CGPoint) -> CGFloat {
        let way = point - rect.center, toSide = rect.width / 2 / max(abs(way.x), 1e-6), toEnd = rect.height / 2 / max(abs(way.y), 1e-6)
        let at = rect.center + way * min(toSide, toEnd)
        return toSide <= toEnd ? (way.x > 0 ? ends[0] + at.y - rect.minY : ends[2] + rect.maxY - at.y) : way.y > 0 ? ends[1] + rect.maxX - at.x : at.x - rect.minX
    }

    private func side(_ at: CGFloat) -> (index: Int, along: CGFloat) {
        let whole = ends[3], at = at - (at / max(whole, 1)).rounded(.down) * whole, index = ends.firstIndex { at < $0 } ?? 3
        return (index, at - (index == 0 ? 0 : ends[index - 1]))
    }

    /// Whether both are on one side of it.
    func isOneSide(_ a: CGFloat, _ b: CGFloat) -> Bool { side(a).index == side(b).index }

    func point(_ at: CGFloat) -> CGPoint {
        let (index, along) = side(at), length = index % 2 == 0 ? rect.width : rect.height, on = length > 2 * corner ? min(max(along, corner), length - corner) : length / 2
        return switch index {
        case 0: CGPoint(x: rect.minX + on, y: rect.minY)
        case 1: CGPoint(x: rect.maxX, y: rect.minY + on)
        case 2: CGPoint(x: rect.maxX - on, y: rect.maxY)
        default: CGPoint(x: rect.minX, y: rect.maxY - on)
        }
    }
}
