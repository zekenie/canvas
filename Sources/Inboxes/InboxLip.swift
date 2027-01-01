import CoreGraphics

/// The inbox's outline and the lip along its foot, as the front of an inbox's tray: as deep whatever stands in it, with a notch in the
/// middle that's as wide too, but in one too narrow for it. World units.
enum InboxLip {
    static let height: CGFloat = 34
    static let cornerRadius: CGFloat = 12
    /// The notch: how wide it is at its shoulders, and how deep.
    static let notch = CGSize(width: 150, height: 17)

    /// The whole shape: square on top, where it's open, and rounded at its foot.
    static func well(_ box: CGRect) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: box.minX, y: box.minY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.minY))
        addFoot(of: box, to: path)
        return path
    }

    /// The lip, from side to side, its top edge going down round the notch.
    static func path(in box: CGRect) -> CGPath {
        let top = max(box.minY, box.maxY - height), path = CGMutablePath()
        let width = min(notch.width, box.width / 2), left = box.midX - width / 2
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: left + x * width / notch.width, y: top + y) }
        func curve(_ to: CGPoint, _ one: CGPoint, _ two: CGPoint) { path.addCurve(to: to, control1: one, control2: two) }
        path.move(to: CGPoint(x: box.minX, y: top))
        path.addLine(to: at(8, 0))
        curve(at(19, 8), at(15, 0), at(17, 3))
        path.addLine(to: at(20, 10))
        curve(at(31, notch.height), at(22, 15), at(25, notch.height))
        path.addLine(to: at(119, notch.height))
        curve(at(130, 10), at(125, notch.height), at(128, 15))
        path.addLine(to: at(131, 8))
        curve(at(142, 0), at(133, 3), at(135, 0))
        path.addLine(to: CGPoint(x: box.maxX, y: top))
        addFoot(of: box, to: path)
        return path
    }

    /// Down the right side, round both corners and up the left.
    private static func addFoot(of box: CGRect, to path: CGMutablePath) {
        let radius = max(0, min(cornerRadius, box.width / 2, box.height / 2))
        path.addArc(tangent1End: CGPoint(x: box.maxX, y: box.maxY), tangent2End: CGPoint(x: box.minX, y: box.maxY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: box.minX, y: box.maxY), tangent2End: CGPoint(x: box.minX, y: box.minY), radius: radius)
        path.closeSubpath()
    }
}
