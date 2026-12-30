import AppKit
import Canvas
import Colors
import Scheduling
import Titles
import Types

/// On the main actor as a whole, so its drawing helpers share the protocol's isolation.
@MainActor
struct SubboardDefinition {}

/// A card, the whole frame, so its outline is its edge: a body that shows what its board holds, its
/// preview, the core's rough picture of it, fitted; until that's ready, how many shapes ("12
/// shapes"); and with nothing to show, the kind's symbol over "Empty"; in an indigo border. Its title is
/// Titles' pill above it, after the symbol, as every titled shape's is. Everything is clipped to
/// the card. With a time it's another card, as long as that (`SlotCard`).
extension SubboardDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Subboard>, in context: RenderContext) {
        if let slot = shape[SlotProperty.self] { return SlotCard.draw(shape, slot, in: context) }
        let card = shape.frame, cg = context.cg, path = SubboardStyle.path(card)
        let colors = context.colors(of: shape)
        context.fillWithShadow(path, colors.map { NSColor(cgColor: $0.surface) ?? SubboardStyle.cardFill } ?? SubboardStyle.cardFill)
        cg.saveGState()
        cg.addPath(path)
        cg.clip()
        // Its values, along the foot, when it has any: the picture is fitted above them.
        let foot = context.valuesFoot(of: shape, in: card), above = foot?.above(card) ?? card
        if !context.drawBoardPreview(ofBoardOwnedBy: shape.id, in: SubboardStyle.preview(in: card, above: above), maxScale: SubboardStyle.previewMaxScale) {
            drawCaption(context.shapeCount(inBoardOwnedBy: shape.id), in: above, solid: colors?.solid)
        }
        foot?.draw(in: cg)
        cg.restoreGState()
        SubboardStyle.stroke(card, colors?.solid ?? SubboardStyle.border.cgColor, width: SubboardStyle.borderWidth, cg: cg)
    }

    func indicatorPath(of shape: ShapeRecord<Subboard>, in context: ShapeContext) -> CGPath {
        SubboardStyle.path(context.frame(of: shape), radius: shape[SlotProperty.self] == nil ? SubboardStyle.cornerRadius : SlotStyle.cornerRadius)
    }

    /// "1 shape", "12 shapes" in the middle of the card, while its preview is built; for an empty
    /// board, the symbol over "Empty", the caption alone where there's no room for both; nothing
    /// where there's none for a line. The symbol isn't drawn for a count, so a card that's about
    /// to show its preview doesn't flash it.
    private func drawCaption(_ count: Int, in card: CGRect, solid: CGColor?) {
        let height = SubboardStyle.captionLineHeight
        guard card.height >= height, card.width > SubboardStyle.padding * 2 else { return }
        var top = card.midY - height / 2
        if count == 0, let glyph = SubboardStyle.glyph(in: solid) {
            let size = glyph.size, total = size.height + SubboardStyle.captionSpacing + height
            if total <= card.height - SubboardStyle.padding * 2, size.width <= card.width - SubboardStyle.padding * 2 {
                let y = card.midY - total / 2
                glyph.draw(in: CGRect(x: card.midX - size.width / 2, y: y, width: size.width, height: size.height),
                           from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                top = y + size.height + SubboardStyle.captionSpacing
            }
        }
        let text = NSAttributedString(string: SubboardStyle.caption(of: count), attributes: SubboardStyle.caption)
        text.draw(with: CGRect(x: card.minX + SubboardStyle.padding, y: top, width: card.width - SubboardStyle.padding * 2, height: height),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

extension SubboardDefinition: BoardOwning {}

/// Put on a day's hours it's as long as its slot; its own size, which is its box's, waits for when it has no time.
extension SubboardDefinition: SlotSized {
    func unscheduledSize(of shape: ShapeRecord<Subboard>, in context: ShapeContext) -> CGSize { shape.frame.size }
}

/// Its name is typed in its pill as it's put down; Return and a double-click on it show its board (Boards').
extension SubboardDefinition: NamedAsPlaced {
    var kindName: String { "Subboard" }
    /// On a day's hours a drag makes one, which Escape takes back.
    func isTakenBack(_ shape: ShapeRecord<Subboard>) -> Bool { shape[SlotProperty.self] != nil }

    /// In a slot, where its card says it: a pill's place would be the slot above.
    func editingFrame(of shape: ShapeRecord<Subboard>, in context: ShapeContext) -> CGRect? {
        let frame = context.frame(of: shape), row = TitleField.pillRow(above: frame, zoom: context.zoom)
        guard shape[SlotProperty.self] != nil else { return row }
        return row.offsetBy(dx: SlotStyle.inset / 2, dy: frame.minY + SlotLayout.nameMiddle(in: frame.height) - row.midY)
    }
}
