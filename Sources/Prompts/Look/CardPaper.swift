import AppKit
import Canvas

/// The paper a file and a prompt are drawn on.
@MainActor
enum CardPaper {
    static func draw(_ frame: CGRect, in context: RenderContext) {
        context.fillWithShadow(PromptStyle.path(frame), PromptStyle.paper)
    }

    /// A prompt's: its corner cut across, and the paper folded back over it.
    static func drawFolded(_ frame: CGRect, corner: CGFloat, flap: NSColor, in context: RenderContext) {
        context.fillWithShadow(PromptStyle.path(frame, corner: corner), PromptStyle.paper)
        let x = frame.maxX, y = frame.minY, cg = context.cg
        cg.move(to: CGPoint(x: x - corner, y: y))
        cg.addLine(to: CGPoint(x: x, y: y + corner))
        cg.addLine(to: CGPoint(x: x - corner + 4, y: y + corner))
        cg.addCurve(to: CGPoint(x: x - corner, y: y + corner - 4), control1: CGPoint(x: x - corner + 1, y: y + corner), control2: CGPoint(x: x - corner, y: y + corner - 1))
        cg.closePath()
        cg.setFillColor(flap.cgColor)
        cg.fillPath()
    }

    /// A ring round a file a run has open, or that the answer shown read.
    static func drawRead(_ frame: CGRect, in context: RenderContext) {
        let off = PromptStyle.ringStandoff / context.zoom
        context.cg.setStrokeColor(PromptStyle.accent.cgColor)
        context.cg.setLineWidth(PromptStyle.ringWidth / context.zoom)
        context.cg.addPath(PromptStyle.path(frame.insetBy(dx: -off, dy: -off), radius: PromptStyle.cornerRadius + off))
        context.cg.strokePath()
    }

    /// Zoomed out: the paper in a ring as wide on screen at every zoom.
    static func drawSkeleton(_ frame: CGRect, in context: RenderContext) {
        let cg = context.cg, width = PromptStyle.borderWidth / context.zoom, inside = frame.insetBy(dx: width, dy: width)
        cg.setFillColor(PromptStyle.skeletonEdge.cgColor)
        cg.fill(frame)
        guard !inside.isEmpty else { return }
        cg.setFillColor(PromptStyle.paper.cgColor)
        cg.fill(inside)
    }
}
