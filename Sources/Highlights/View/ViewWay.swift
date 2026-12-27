import Canvas
import CoreGraphics
import Foundation
import Geometry

/// How the view gets from one place on the board to another, by the part of the time gone (0 to 1). It slides, zooming about the one point
/// that stays where it is by even parts of a doubling. Further than that, the two views are laid side by side, the way the new one lies, and
/// it slides from one to the other: what lies between is folded away in the seam. Pure.
struct ViewWay {
    enum Kind: Equatable {
        case slides
        /// How far the picture of the view left moves, in view points: about a view.
        case folds(CGVector)
    }

    let from: Camera
    let to: Camera
    let kind: Kind
    /// Milliseconds.
    let duration: Double

    /// `dots` is how far apart the canvas's dots are, in world units: a whole number of them is folded away, so the canvas runs on across
    /// the seam.
    init(from: Camera, to: Camera, view: CGSize, dots: CGFloat) {
        self.from = from
        self.to = to
        // How far in views: how much of a view's width (or height) passes the middle, a view being as wide as it is on average on the way.
        let middle = CGPoint(x: view.width / 2, y: view.height / 2), a = from.toWorld(middle), b = to.toWorld(middle)
        let turn = log(to.zoom / from.zoom), zooms = abs(turn) >= 1e-3
        let wide = zooms ? (1 / from.zoom - 1 / to.zoom) / turn : 1 / to.zoom, long = max(hypot(b.x - a.x, b.y - a.y), 1e-6)
        let way = CGVector(dx: (b.x - a.x) / long, dy: (b.y - a.y) / long)
        let one = min(view.width / max(abs(way.dx), 1e-6), view.height / max(abs(way.dy), 1e-6))
        let far = long / wide / one + HighlightsStyle.doubling * abs(turn) / log(2)
        let wider = min(max(view.width / HighlightsStyle.usualWidth, 1), HighlightsStyle.mostWider)
        func time(_ views: CGFloat) -> Double { HighlightsStyle.least + HighlightsStyle.perView * Double(views * wider) }
        guard far > max(1, HighlightsStyle.slides / wider) else {
            kind = .slides
            duration = time(far)
            return
        }
        var by = CGVector(dx: way.dx * one, dy: way.dy * one)
        if !zooms {
            var gap = dots
            while gap * to.zoom < 16 { gap *= 2 }
            func whole(_ far: CGFloat, _ moved: CGFloat) -> CGFloat { (far - ((far - moved / to.zoom) / gap).rounded(.towardZero) * gap) * to.zoom }
            by = CGVector(dx: whole(b.x - a.x, by.dx), dy: whole(b.y - a.y, by.dy))
        }
        kind = .folds(by)
        duration = time(1)
    }

    /// Where the camera is. In a fold it is by the new place from the start, the view left drawn over it (`left(at:)`).
    func camera(at part: CGFloat) -> Camera {
        let e = Self.travelled(part)
        switch kind {
        case .slides:
            let wide = 1 / from.zoom, narrow = 1 / to.zoom, zooms = abs(log(to.zoom / from.zoom)) >= 1e-3
            let along = zooms ? (wide * pow(narrow / wide, e) - wide) / (narrow - wide) : e
            return CanvasEditor.camera(between: from, and: to, at: along)
        case .folds(let by):
            return Camera(origin: CGPoint(x: to.origin.x - by.dx * (1 - e) / to.zoom, y: to.origin.y - by.dy * (1 - e) / to.zoom), zoom: to.zoom)
        }
    }

    /// Where it is all the way between, for the minimap, where a fold leaves some of it out.
    func seen(at part: CGFloat) -> Camera {
        let e = Self.travelled(part)
        return Camera(origin: CGPoint(x: mix(from.origin.x, to.origin.x, e), y: mix(from.origin.y, to.origin.y, e)), zoom: mix(from.zoom, to.zoom, e))
    }

    /// How far the picture of the view left has gone, in view points; nil where there is none.
    func left(at part: CGFloat) -> CGVector? {
        guard case .folds(let by) = kind else { return nil }
        let e = Self.travelled(part)
        return CGVector(dx: -by.dx * e, dy: -by.dy * e)
    }

    /// Quick to leave, slow to stop: the timing curve (0.35, 0, 0.4, 1), at its fastest a third of the way through.
    nonisolated static func travelled(_ part: CGFloat) -> CGFloat {
        guard part > 0 else { return 0 }
        guard part < 1 else { return 1 }
        func along(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { 3 * a * t * (1 - t) * (1 - t) + 3 * b * t * t * (1 - t) + t * t * t }
        var low: CGFloat = 0, high: CGFloat = 1
        for _ in 0..<30 {
            let middle = (low + high) / 2
            if along(0.35, 0.4, middle) < part { low = middle } else { high = middle }
        }
        return along(0, 1, (low + high) / 2)
    }
}
