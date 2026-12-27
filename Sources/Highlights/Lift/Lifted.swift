import Canvas
import CoreGraphics
import Geometry

/// A shape up off the board at one moment, and which of it is meant.
struct Lifted {
    let record: AnyShapeRecord
    /// Its places among the targets, and where each is.
    let targets: [(index: Int, place: HighlightPlace)]
    /// 0 on the board, 1 held, and past it as it jumps.
    let height: CGFloat
    /// Under 1 as it fades in where it will stay, with less motion asked for.
    let opacity: CGFloat
    /// Since it began to come up, in milliseconds.
    let since: Double
    /// What of it was meant by the highlight this one took over from, while it was up already; nil for one that came up itself.
    let before: LiftedArea?
    let form: Form

    enum Form {
        case card(LiftedCard)
        case line(LiftedLine)
    }

    var id: ShapeID { record.id }
}

/// What of a card is meant: all of it, or its rows and words (world units where it lies).
enum LiftedArea: Equatable {
    case whole
    case bands([CGRect])
}

/// A card, or a region that holds shapes, as it is held up.
struct LiftedCard {
    /// Where it lies, in view points.
    let view: CGRect
    /// How far each end of its longer side moves out once it is held.
    let out: CGFloat
    /// How round its corners are, in view points.
    let radius: CGFloat
    /// Whether shapes lie on it: only its paper comes up, straight toward the person, and they stay where they are.
    let isRegion: Bool
    let area: LiftedArea
    let zoom: CGFloat
    /// The view's corner, in world units.
    private let origin: CGPoint

    init(_ view: CGRect, out: CGFloat, radius: CGFloat, isRegion: Bool, area: LiftedArea, camera: Camera) {
        self.view = view
        self.out = out
        self.radius = radius
        self.isRegion = isRegion
        self.area = area
        zoom = camera.zoom
        origin = camera.origin
    }

    /// How much bigger it is at a height.
    func scale(_ height: CGFloat) -> CGFloat { 1 + 2 * out * height / max(view.width, view.height, 1) }

    private func up(_ height: CGFloat) -> CGFloat { isRegion ? 0 : LiftStyle.up * height }

    /// Where a rect of the view that lies on it is at a height, in view points.
    func raised(_ rect: CGRect, _ height: CGFloat) -> CGRect {
        let k = scale(height)
        return CGRect(x: view.midX + (rect.minX - view.midX) * k, y: view.midY + (rect.minY - view.midY) * k - up(height), width: rect.width * k, height: rect.height * k)
    }

    /// Where a point on it is at a height; and which one of it, where it lies, is at a point then.
    func raised(_ point: CGPoint, _ height: CGFloat) -> CGPoint { raised(CGRect(origin: point, size: .zero), height).origin }
    func lying(_ point: CGPoint, _ height: CGFloat) -> CGPoint {
        let k = scale(height)
        return CGPoint(x: view.midX + (point.x - view.midX) / k, y: view.midY + (point.y + up(height) - view.midY) / k)
    }

    /// Where it is at a height.
    func rect(_ height: CGFloat) -> CGRect { raised(view, height) }

    /// Where it lies, in world units.
    var worldView: CGRect { CGRect(x: origin.x + view.minX / zoom, y: origin.y + view.minY / zoom, width: view.width / zoom, height: view.height / zoom) }

    /// From where it lies to where it is drawn at a height, in world units.
    func transform(_ height: CGFloat) -> CGAffineTransform {
        let k = scale(height), middle = CGPoint(x: origin.x + view.midX / zoom, y: origin.y + view.midY / zoom)
        return CGAffineTransform(translationX: middle.x, y: middle.y - up(height) / zoom).scaledBy(x: k, y: k).translatedBy(x: -middle.x, y: -middle.y)
    }
}

/// An arrow's line, as it is held up: wider, over everything on the board, with its words in their pill.
struct LiftedLine {
    let strokes: ShapeStrokes
    /// Its words' pill, in world units where it lies; nil for one that says nothing.
    let pill: CGRect?
    let zoom: CGFloat

    /// How wide the line is at a height, and how far up, world units.
    func width(_ height: CGFloat) -> CGFloat { strokes.width + 2 * LiftStyle.lineGrows * height / zoom }
    func up(_ height: CGFloat) -> CGFloat { LiftStyle.lineUp * height / zoom }

    /// Its line and what is at its ends at a height, before it is moved up, to be stroked. The line runs whole under its words' pill.
    func path(_ height: CGFloat) -> CGPath {
        let path = CGMutablePath(), ends = strokes.ends.subpaths, most = ends.count > 1 ? LiftStyle.headsGrow : LiftStyle.headGrows
        let wide = width(height), k = mix(1, max(1, min(wide / max(strokes.width, 1e-6), most)), min(height, 1))
        path.addPath(strokes.line)
        guard let start = strokes.line.startPoint else { return path }
        let end = strokes.line.currentPoint, middle = strokes.line.copy(strokingWithWidth: max(strokes.width, 1), lineCap: .round, lineJoin: .round, miterLimit: 10)
        // Each about its tip, which is the line's end it is nearer.
        let marks = ends.compactMap { mark in
            mark.startPoint.map { at in LineMark(mark, tip: at.distance(to: start) < at.distance(to: end) ? start : end, on: middle) }
        }
        for tip in [start, end] {
            // What stands on the line off its tip, one behind the other (the two bars of "one"), stays apart as they get wider.
            var past: CGFloat?
            for mark in marks.filter({ $0.tip == tip }).sorted(by: { $0.far < $1.far }) {
                var more: CGFloat = 0
                if mark.isOnLine {
                    let half = mark.half * k, at = max(mark.far * k, past.map { $0 + half + wide + LiftStyle.barsApart * min(height, 1) / zoom } ?? 0)
                    (more, past) = (at - mark.far * k, at + half)
                }
                path.addPath(mark.path, transform: CGAffineTransform(translationX: tip.x + mark.way.dx * more, y: tip.y + mark.way.dy * more)
                    .scaledBy(x: k, y: k).translatedBy(x: -tip.x, y: -tip.y))
            }
        }
        return path
    }

    /// From where the pill lies to where it is drawn at a height, in world units.
    func pillTransform(_ height: CGFloat) -> CGAffineTransform {
        guard let pill else { return .identity }
        let k = 1 + 2 * LiftStyle.labelGrows * height / max(pill.width * zoom, pill.height * zoom, 1), middle = pill.center
        return CGAffineTransform(translationX: middle.x, y: middle.y - up(height)).scaledBy(x: k, y: k).translatedBy(x: -middle.x, y: -middle.y)
    }

    static func rounded(_ rect: CGRect) -> CGPath {
        let round = min(rect.width, rect.height) / 2
        return CGPath(roundedRect: rect, cornerWidth: round, cornerHeight: round, transform: nil)
    }
}

/// Something a line is drawn with at one of its ends: a head, a crow's toe, a bar.
private struct LineMark {
    let path: CGPath
    let tip: CGPoint
    /// How far its middle is from the tip, and which way.
    let far: CGFloat
    let way: CGVector
    /// How far it reaches from its middle, that way.
    let half: CGFloat
    /// Whether it stands on the line clear of its tip, as a bar does: a head has the tip in it, and a toe comes in from the side.
    let isOnLine: Bool

    init(_ path: CGPath, tip: CGPoint, on line: CGPath) {
        let middle = path.boundingBoxOfPath.center, far = middle.distance(to: tip)
        let way = far > 0 ? CGVector(dx: (middle.x - tip.x) / far, dy: (middle.y - tip.y) / far) : .zero
        var points: [CGPoint] = []
        path.applyWithBlock { element in
            let count = switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: 1
            case .addQuadCurveToPoint: 2
            case .addCurveToPoint: 3
            default: 0
            }
            for i in 0..<count { points.append(element.pointee.points[i]) }
        }
        (self.path, self.tip, self.far, self.way) = (path, tip, far, way)
        half = points.map { abs(($0.x - middle.x) * way.dx + ($0.y - middle.y) * way.dy) }.max() ?? 0
        isOnLine = far - half > 1 && line.contains(middle)
    }
}
