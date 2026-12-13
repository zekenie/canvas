import Adornments
import AppKit
import Canvas
import Geometry

/// Where the pill stands: after the last chip of the shape's row if that is clear of other shapes and inside the window, else on a
/// line of its own above the chips, else under the shape; and once it has stood above or under, it keeps that side while there is
/// room on it.
struct PillPlacement: Equatable {
    /// In world units, where it stands.
    let rect: CGRect
    /// World units for a point of the pill at the zoom now: as big as the shape's chips are.
    let unit: CGFloat
    let side: FormulaPillInfo.Side
}

@MainActor
extension CanvasEditor {
    /// The chips a pill stands after: those of the shape's row, or the tab on its top edge.
    private func chips(of id: ShapeID) -> [CGRect] {
        adornmentFrames(of: id).filter { $0.adornment.placement == .aboveTopLeft || $0.adornment.placement == .onTopEdge }.map(\.rect)
    }

    /// World units for a point of a shape's pill: its chips' own, so the pill is as big as they are at every zoom.
    func pillUnit(for id: ShapeID) -> CGFloat {
        chips(of: id).first.map { $0.height / AdornmentLayout.rowHeight } ?? AdornmentLayout.scale(atZoom: camera.zoom)
    }

    /// Where a pill of `size`, in points of its own, stands for a shape's answer, which stands at `answer`; nil for a shape that is not
    /// on the board shown or is drawn as a skeleton. `stood` is the side it stood on.
    ///
    /// Where the shape fills the window, so there is room neither above it nor under it, the pill stands over it at the window's top,
    /// or its bottom where the answer is at the top.
    func pillPlacement(for id: ShapeID, size: CGSize, unit: CGFloat, answer: CGRect?, stood: FormulaPillInfo.Side?) -> PillPlacement? {
        guard !drawsSkeleton(of: id), let record = document[id], let bounds = shapeContext.bounds(of: [id]) else { return nil }
        let chips = chips(of: id), width = size.width * unit, height = size.height * unit
        let room = unobscuredViewport.isEmpty ? nil : camera.toWorld(unobscuredViewport).insetBy(dx: FacesStyle.pillMargin * unit, dy: FacesStyle.pillMargin * unit)
        let rowTop = chips.map(\.minY).min() ?? bounds.minY - (AdornmentLayout.rowGap + AdornmentLayout.rowHeight) * unit
        let rowMiddle = chips.first?.midY ?? rowTop + AdornmentLayout.rowHeight * unit / 2
        let lift = FacesStyle.pillLift * unit, x = room.map { max($0.minX, min(bounds.minX, $0.maxX - width)) } ?? bounds.minX
        func place(_ side: FormulaPillInfo.Side, x: CGFloat, y: CGFloat) -> PillPlacement {
            PillPlacement(rect: CGRect(x: x, y: y, width: width, height: height), unit: unit, side: side)
        }
        let after = place(.after, x: (chips.map(\.maxX).max() ?? bounds.minX) + FacesStyle.pillGap * unit, y: rowMiddle - height / 2)
        let above = place(.above, x: x, y: rowTop - lift - height)
        // Under a container's title rather than under the container, which may be as tall as the board.
        let below = place(.below, x: x, y: registry.isContainer(record) ? bounds.minY + FacesStyle.pillUnderTitle * unit : bounds.maxY + lift)
        func isInside(_ place: PillPlacement) -> Bool { room?.contains(place.rect) ?? true }
        func isClear(_ place: PillPlacement) -> Bool { self.isClear(place.rect, of: id, bounds: bounds, unit: unit) }

        if stood == nil, isInside(after), isClear(after) { return after }
        let sides = switch stood {
        case .below?: [below, above]
        case .above?: [above, below]
        default: isInside(below) && isClear(below) && !isClear(above) ? [below, above] : [above, below]
        }
        if let inside = sides.first(where: isInside) { return inside }
        guard let room, room.intersects(bounds) else { return sides[0] }
        let top = place(.above, x: x, y: room.minY)
        return answer.map { top.rect.insetBy(dx: -lift, dy: -lift).intersects($0) } ?? false ? place(.below, x: x, y: room.maxY - height) : top
    }

    /// Whether no other shape, with the room its chips take and a little round it, is where the rect is. Of a container the shape is in,
    /// only its title's tab.
    private func isClear(_ rect: CGRect, of id: ShapeID, bounds own: CGRect, unit: CGFloat) -> Bool {
        let pad = FacesStyle.pillGap * unit
        for other in paintOrder(in: rect.insetBy(dx: -pad, dy: -(AdornmentLayout.rowReach * unit + pad))) where other.id != id {
            // Only what stands on the board: a shape with a box, not the arrows that cross it.
            guard let bounds = shapeContext.solidBounds(of: other.id) else { continue }
            let reach = adornmentExtent(of: other)
            let occupied = bounds.contains(own) && registry.isContainer(other)
                ? CGRect(x: bounds.minX, y: bounds.minY - reach, width: FacesStyle.titleRoom * unit, height: reach + AdornmentLayout.tabHeight * unit)
                : CGRect(x: bounds.minX - pad, y: bounds.minY - reach, width: bounds.width + 2 * pad, height: bounds.height + reach + pad)
            if occupied.intersects(rect) { return false }
        }
        return true
    }
}
