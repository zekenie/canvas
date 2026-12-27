import Canvas
import CoreGraphics
import Geometry

/// Where the view comes to rest to show what is pointed at, or that it stays where it is: it moves only when it has to. Pure.
struct ViewLanding {
    /// Where the view is, or is headed.
    var from: Camera
    /// The part of it that nothing covers, in view points.
    var clear: ClearView
    /// What is pointed at, the first first, and all of that with what it leads to: world units.
    var targets: [CGRect]
    var bounds: CGRect
    /// A later one of a run goes no further than it must, so what came before it is mostly still in view.
    var isLater = false

    /// The camera that shows it; nil where it is comfortably in view already, and can be made out.
    func camera() -> Camera? {
        guard let first = targets.first, !clear.rect.isEmpty else { return nil }
        // At the person's zoom where that reads and it fits.
        let keep = from.zoom >= HighlightsStyle.reads ? from.zoom : 1
        // What has to show: all of it; else what is pointed at without what it leads to; else the first and those after it that fit with it.
        var got = framed(bounds, targets, keep), isWithoutRest = false
        if got == nil {
            got = framed(targets.reduce(CGRect.null) { $0.union($1) }, targets, keep)
            isWithoutRest = got != nil
        }
        if got == nil {
            for target in targets {
                let list = (got?.list ?? []) + [target]
                got = framed(list.reduce(CGRect.null) { $0.union($1) }, list, keep) ?? got
            }
        }
        // Of something bigger than the view reads, all of it at any size.
        let shown = got ?? Framed(rect: first, list: [first], camera: camera(first, zoom: min(keep, fit(first, clear.rect)), in: clear.rect))
        if from.zoom >= min(HighlightsStyle.madeOut, shown.camera.zoom) - 1e-6, shows(shown.rect, shown.list, from) { return nil }
        let landed = landed(shown, leaningTo: isWithoutRest ? bounds.center : nil)
        return isSame(landed, from) ? nil : landed
    }

    private struct Framed {
        var rect: CGRect
        var list: [CGRect]
        var camera: Camera
    }

    private func landed(_ shown: Framed, leaningTo rest: CGPoint?) -> Camera {
        if isLater, abs(from.zoom - shown.camera.zoom) < 1e-3 {
            let near = nearest(shown, to: from.toWorld(clear.rect.center)), size = clear.rect.size
            // Not where that leaves the old view altogether.
            if abs(near.origin.x - from.origin.x) * from.zoom < size.width, abs(near.origin.y - from.origin.y) * from.zoom < size.height { return near }
        }
        // What it leads to doesn't fit: as much of that as leaves the thing in the middle half.
        return rest.map { nearest(shown, to: $0) } ?? shown.camera
    }

    /// The whole of the clear view, and what is left of it beside and over what covers its corners.
    private var areas: [CGRect] {
        let whole = clear.rect
        guard !clear.covered.isEmpty else { return [whole] }
        var beside = whole, over = whole
        for corner in clear.covered {
            if corner.midX < whole.midX {
                beside.size.width -= max(0, corner.maxX - beside.minX)
                beside.origin.x = max(beside.minX, corner.maxX)
            } else {
                beside.size.width = min(beside.width, corner.minX - beside.minX)
            }
            if corner.midY < whole.midY {
                over.size.height -= max(0, corner.maxY - over.minY)
                over.origin.y = max(over.minY, corner.maxY)
            } else {
                over.size.height = min(over.height, corner.minY - over.minY)
            }
        }
        return [whole, beside, over].filter { $0.width > 0 && $0.height > 0 }
    }

    private func fit(_ rect: CGRect, _ area: CGRect) -> CGFloat {
        let margin = HighlightsStyle.margin
        return min((area.width - margin * 2) / max(rect.width, 1), (area.height - margin * 2 - HighlightsStyle.title) / max(rect.height, 1))
    }

    /// `rect` in the middle of an area, or as little under it as leaves room for the title over it.
    private func camera(_ rect: CGRect, zoom: CGFloat, in area: CGRect) -> Camera {
        let zoom = min(max(zoom, Camera.zoomRange.lowerBound), Camera.zoomRange.upperBound)
        var camera = Camera(origin: CGPoint(x: rect.midX - area.midX / zoom, y: rect.midY - area.midY / zoom), zoom: zoom)
        let lack = area.minY + HighlightsStyle.margin + HighlightsStyle.title - camera.toView(rect).minY
        let room = area.maxY - HighlightsStyle.margin - camera.toView(rect).maxY
        if lack > 0, room > 0 { camera.origin.y -= min(lack, room) / zoom }
        return camera
    }

    /// `rect` as large as the person's zoom has it and an area holds it, clear of what covers a corner; nil when that makes it too small.
    private func framed(_ rect: CGRect, _ list: [CGRect], _ keep: CGFloat) -> Framed? {
        guard !rect.isNull else { return nil }
        var best: Camera?
        for area in areas {
            let zoom = min(keep, fit(rect, area))
            guard zoom >= HighlightsStyle.madeOut else { continue }
            let camera = camera(rect, zoom: zoom, in: area)
            // The first of equals: the whole view.
            if shows(rect, list, camera), best.map({ camera.zoom > $0.zoom + 1e-6 }) ?? true { best = camera }
        }
        return best.map { Framed(rect: rect, list: list, camera: $0) }
    }

    /// Whether `rect` is whole in the view with room for its mark, and none of `list` is under what covers a corner.
    private func shows(_ rect: CGRect, _ list: [CGRect], _ camera: Camera) -> Bool {
        let view = camera.toView(rect), margin = HighlightsStyle.margin, slack: CGFloat = 0.5
        guard view.minX >= clear.rect.minX + margin - slack, view.maxX <= clear.rect.maxX - margin + slack,
              view.minY >= clear.rect.minY + margin + HighlightsStyle.title - slack, view.maxY <= clear.rect.maxY - margin + slack else { return false }
        return list.allSatisfy { isClear($0, camera) }
    }

    /// The corner may cover a part of a region, never of a card.
    private func isClear(_ rect: CGRect, _ camera: Camera) -> Bool {
        let view = camera.toView(rect)
        return view.width > clear.rect.width / 2 || view.height > clear.rect.height / 2 || !clear.covered.contains { $0.intersects(view) }
    }

    /// The least move from a view with `point` in its middle that has the thing whole in the middle half, with room for its mark.
    private func nearest(_ shown: Framed, to point: CGPoint) -> Camera {
        let zoom = shown.camera.zoom, rect = shown.rect, area = clear.rect, margin = HighlightsStyle.margin, title = HighlightsStyle.title
        /// A value moved the least that puts it between two others, or half way where they cross.
        func least(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { low > high ? (low + high) / 2 : min(max(value, low), high) }
        let half = CGSize(width: area.width / 2 / zoom, height: area.height / 2 / zoom)
        let x = least(point.x, rect.midX - half.width / 2, rect.midX + half.width / 2)
        let y = least(point.y, rect.midY - half.height / 2, rect.midY + half.height / 2)
        let middle = CGPoint(x: least(x, rect.maxX + margin / zoom - half.width, rect.minX - margin / zoom + half.width),
                             y: least(y, rect.maxY + margin / zoom - half.height, rect.minY - (margin + title) / zoom + half.height))
        var camera = Camera(origin: CGPoint(x: middle.x - area.midX / zoom, y: middle.y - area.midY / zoom), zoom: zoom)
        // Clear of what covers a corner, the shorter way.
        for corner in clear.covered where !isClear(rect, camera) {
            let view = camera.toView(rect)
            guard corner.intersects(view) else { continue }
            let across = corner.midX < area.midX ? corner.maxX - view.minX : corner.minX - view.maxX
            let along = corner.midY < area.midY ? corner.maxY - view.minY : corner.minY - view.maxY
            if abs(across) < abs(along) { camera.origin.x -= across / zoom } else { camera.origin.y -= along / zoom }
        }
        return shows(rect, shown.list, camera) ? camera : shown.camera
    }

    private func isSame(_ a: Camera, _ b: Camera) -> Bool {
        abs(a.zoom / b.zoom - 1) < 1e-4 && abs(a.origin.x - b.origin.x) * b.zoom < 0.5 && abs(a.origin.y - b.origin.y) * b.zoom < 0.5
    }
}
