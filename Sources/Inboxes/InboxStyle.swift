import AppKit
import Palette
import Titles

/// The inbox's look: a step below the canvas where a frame is a step above it, with a lip along its foot. Its sides are a frame's hairline,
/// down to the lip, and nothing is drawn across the top. A color of its own is on its sides whole, and a little of it in the well and
/// more in the lip; what would take what's dragged has the accent there. Each color follows the appearance it's drawn in.
@MainActor
enum InboxStyle {
    static let well = NSColor(name: nil) { $0.isDark ? NSColor(white: 0.07, alpha: 1) : NSColor(white: 0.925, alpha: 1) }
    static let lip = NSColor(name: nil) { $0.isDark ? NSColor(white: 0.26, alpha: 1) : NSColor(white: 0.82, alpha: 1) }
    static let side = NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: 0.14) : NSColor(white: 0, alpha: 0.12) }
    static let sideWidth: CGFloat = 1
    /// How much of its color is over the well and the lip.
    static let colorInWell: CGFloat = 0.06
    static let colorInLip: CGFloat = 0.38
    /// How much of the accent is, while it would take what's dragged.
    static let takingInWell: CGFloat = 0.16
    static let takingInLip: CGFloat = 0.6
    /// The kind's color where an inbox is shown by its kind.
    static let tint = NSColor.systemGray

    /// What VoiceOver reads as its value.
    static func accessibleContents(_ count: Int) -> String {
        switch count {
        case 0: "Empty"
        case 1: "1 shape"
        default: "\(count.formatted()) shapes"
        }
    }

    /// Its title's tab, in the well's color and the sides'.
    static func tab(of color: NSColor?) -> TitleTabLook {
        guard let color else { return TitleTabLook(surface: well, edge: side) }
        return TitleTabLook(surface: NSColor(name: nil) { appearance in
            var mixed = well
            appearance.performAsCurrentDrawingAppearance {
                mixed = (NSColor(cgColor: well.cgColor) ?? well).blended(withFraction: colorInWell, of: NSColor(cgColor: color.cgColor) ?? color) ?? well
            }
            return mixed
        }, edge: color)
    }

    static func draw(_ box: CGRect, zoom: CGFloat, color: CGColor?, isTaking: Bool, in cg: CGContext) {
        cg.saveGState()
        fill(InboxLip.well(box), with: well, tint: tint(color, isTaking: isTaking, colorInWell, takingInWell), in: cg)
        fill(InboxLip.path(in: box), with: lip, tint: tint(color, isTaking: isTaking, colorInLip, takingInLip), in: cg)
        let width = sideWidth / zoom, foot = max(box.minY, box.maxY - InboxLip.height)
        cg.setFillColor(color ?? side.cgColor)
        cg.fill([CGRect(x: box.minX, y: box.minY, width: width, height: foot - box.minY),
                 CGRect(x: box.maxX - width, y: box.minY, width: width, height: foot - box.minY)])
        cg.restoreGState()
    }

    static func drawSkeleton(_ box: CGRect, color: CGColor?, isTaking: Bool, in cg: CGContext) {
        let lipTop = max(box.minY, box.maxY - InboxLip.height)
        fill(CGPath(rect: box, transform: nil), with: well, tint: tint(color, isTaking: isTaking, colorInWell, takingInWell), in: cg)
        fill(CGPath(rect: CGRect(x: box.minX, y: lipTop, width: box.width, height: box.maxY - lipTop), transform: nil), with: lip,
             tint: tint(color, isTaking: isTaking, colorInLip, takingInLip), in: cg)
    }

    private static func tint(_ color: CGColor?, isTaking: Bool, _ own: CGFloat, _ taking: CGFloat) -> CGColor? {
        isTaking ? NSColor.controlAccentColor.cgColor.copy(alpha: taking) : color?.copy(alpha: own)
    }

    /// `color` over the path, and over it the tint, if there is one.
    private static func fill(_ path: CGPath, with color: NSColor, tint: CGColor?, in cg: CGContext) {
        for color in [color.cgColor, tint].compactMap({ $0 }) {
            cg.addPath(path)
            cg.setFillColor(color)
            cg.fillPath()
        }
    }
}
