import AppKit
import Canvas
import Colors
import Scheduling
import Titles

/// A card zoomed out (`CustomSkeleton`): fills alone, square (its 10-point corners are 3.5 points
/// on screen at most here, and its outline is its frame's, as the core draws it), with no shadow,
/// symbol or count: its border's color (the solid), the card inside it, and its board's preview, the one
/// picture it draws, as the card asks for it: drawn once it's built and while it's big enough on
/// screen, else nothing. Two fills and the preview; its title is Titles' cover, drawn over it, so a
/// titled card's preview is faint: at full strength its boxes run through the words. In a slot, `SlotCard`'s.
extension SubboardDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<Subboard>, in context: RenderContext) {
        guard shape[SlotProperty.self] == nil else { return SlotCard.drawSkeleton(shape, in: context) }
        let card = shape.frame, cg = context.cg, colors = context.colors(of: shape)
        guard SubboardStyle.skeletonCard(card, solid: colors?.solid, surface: colors?.surface, zoom: context.zoom, cg: cg) else { return }
        cg.saveGState()
        if shape[TitleProperty.self] != nil { cg.setAlpha(SubboardStyle.skeletonPreviewStrength) }
        _ = context.drawBoardPreview(ofBoardOwnedBy: shape.id, in: SubboardStyle.preview(in: card, above: card), maxScale: SubboardStyle.previewMaxScale)
        cg.restoreGState()
    }
}

extension SubboardStyle {
    /// The border is never thinner than this on screen, in view points: a device pixel on a
    /// Retina screen, so it still shows far out. Just under 35% the card's own 1.5 is about that,
    /// so nothing jumps there.
    static let skeletonBorderWidth: CGFloat = 0.5
    /// How strongly a titled card's preview is drawn under its title.
    static let skeletonPreviewStrength: CGFloat = 0.3

    /// The border's color, and the card inside it; false for a card that is all border.
    @discardableResult
    static func skeletonCard(_ card: CGRect, solid: CGColor?, surface: CGColor?, zoom: CGFloat, cg: CGContext) -> Bool {
        cg.setFillColor(solid ?? border.cgColor)
        cg.fill(card)
        let edge = max(borderWidth, skeletonBorderWidth / zoom), inside = card.insetBy(dx: edge, dy: edge)
        guard !inside.isEmpty else { return false }
        cg.setFillColor(surface ?? cardFill.cgColor)
        cg.fill(inside)
        return true
    }
}
