import AppKit
import Canvas

/// GitHub's own mark, in a box 16 a side, its y down: the toolbar's button and the field's.
@MainActor
enum GitHubMark {
    static let side: CGFloat = 16

    /// The toolbar's, in the color of the symbols beside it.
    static let tool = ToolImage {
        let image = NSImage(size: CGSize(width: side, height: side), flipped: true) { rect in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            draw(in: rect, .black, cg)
            return true
        }
        image.isTemplate = true
        return image
    }

    static func draw(in rect: CGRect, _ color: CGColor, _ cg: CGContext) {
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.translateBy(x: rect.minX, y: rect.minY)
        cg.scaleBy(x: rect.width / side, y: rect.height / side)
        cg.addPath(path)
        cg.setFillColor(color)
        cg.fillPath()
    }

    private static let path: CGPath = {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 8, y: 0))
        for c in curves { path.addCurve(to: CGPoint(x: c[4], y: c[5]), control1: CGPoint(x: c[0], y: c[1]), control2: CGPoint(x: c[2], y: c[3])) }
        path.closeSubpath()
        return path
    }()

    /// Each curve's two controls and its end.
    private static let curves: [[CGFloat]] = [
        [12.42, 0, 16, 3.58, 16, 8], [15.999, 11.437, 13.806, 14.491, 10.55, 15.59], [10.15, 15.67, 10, 15.42, 10, 15.21],
        [10, 14.94, 10.01, 14.08, 10.01, 13.01], [10.01, 12.26, 9.76, 11.78, 9.47, 11.53], [11.25, 11.33, 13.12, 10.65, 13.12, 7.58],
        [13.12, 6.7, 12.81, 5.99, 12.3, 5.43], [12.38, 5.23, 12.66, 4.41, 12.22, 3.31], [12.22, 3.31, 11.55, 3.09, 10.02, 4.13],
        [9.38, 3.95, 8.7, 3.86, 8.02, 3.86], [7.34, 3.86, 6.66, 3.95, 6.02, 4.13], [4.49, 3.1, 3.82, 3.31, 3.82, 3.31],
        [3.38, 4.41, 3.66, 5.23, 3.74, 5.43], [3.23, 5.99, 2.92, 6.71, 2.92, 7.58], [2.92, 10.64, 4.78, 11.33, 6.56, 11.53],
        [6.33, 11.73, 6.12, 12.08, 6.05, 12.6], [5.59, 12.81, 4.44, 13.15, 3.72, 11.94], [3.57, 11.7, 3.12, 11.11, 2.49, 11.12],
        [1.82, 11.13, 2.22, 11.5, 2.5, 11.65], [2.84, 11.84, 3.23, 12.55, 3.32, 12.78], [3.48, 13.23, 4, 14.09, 6.01, 13.72],
        [6.01, 14.39, 6.02, 15.02, 6.02, 15.21], [6.02, 15.42, 5.87, 15.66, 5.47, 15.59], [2.202, 14.502, -0.002, 11.444, 0, 8],
        [0, 3.58, 3.58, 0, 8, 0],
    ]
}
