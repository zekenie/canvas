import AppKit
import Canvas
import CoreText

/// How Scheduling looks and what it says.
@MainActor
enum SchedulingStyle {
    /// The outline of the slot a drag is over, and the wash in it; its times on a tab above its top left corner. View points.
    static let lineWidth: CGFloat = 1.5
    static let cornerRadius: CGFloat = 6
    static let wash: CGFloat = 0.12
    static let fontSize: CGFloat = 12
    static let tabPadding = CGSize(width: 6, height: 2)
    static let tabGap: CGFloat = 3
    static let unscheduled = "Off the hours"
    /// Between two in the column that shapes grown past their slots are laid in: room for a title over the lower one. World units.
    static let columnGap: CGFloat = 40
}

/// The slot a dragged shape would take: a quiet outline over where it would lie, and its times.
@MainActor
enum SlotOutline {
    static func draw(_ slot: Slot, in frame: CGRect, _ context: OverlayContext) {
        let cg = context.cg, zoom = context.zoom, accent = NSColor.controlAccentColor
        let radius = min(SchedulingStyle.cornerRadius, frame.height / 2)
        let path = CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.addPath(path)
        cg.setFillColor(accent.withAlphaComponent(SchedulingStyle.wash).cgColor)
        cg.fillPath()
        cg.addPath(path)
        cg.setStrokeColor(accent.cgColor)
        cg.setLineWidth(SchedulingStyle.lineWidth / zoom)
        cg.strokePath()

        let font = NSFont.monospacedDigitSystemFont(ofSize: SchedulingStyle.fontSize / zoom, weight: .medium)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: slot.times(), attributes: [
            .font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): NSColor.alternateSelectedControlTextColor.cgColor,
        ]))
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        let padding = CGSize(width: SchedulingStyle.tabPadding.width / zoom, height: SchedulingStyle.tabPadding.height / zoom)
        let tab = CGRect(x: frame.minX, y: frame.minY - SchedulingStyle.tabGap / zoom - ascent - descent - 2 * padding.height,
                         width: width + 2 * padding.width, height: ascent + descent + 2 * padding.height)
        cg.addPath(CGPath(roundedRect: tab, cornerWidth: 4 / zoom, cornerHeight: 4 / zoom, transform: nil))
        cg.setFillColor(accent.cgColor)
        cg.fillPath()
        cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        cg.textPosition = CGPoint(x: tab.minX + padding.width, y: tab.minY + padding.height + ascent)
        CTLineDraw(line, cg)
    }
}

struct SlotPreview {}

extension SlotPreview: CanvasOverlay {
    var space: OverlaySpace { .world }
    func draw(in context: OverlayContext) { context.editor.scheduling?.drawPreview(in: context) }
}
