import AppKit
import CoreGraphics
import Geometry
import Palette

/// The pointer as it is drawn: its dart, and its words in a pill that grows out from between the dart's wings.
@MainActor
final class PointerDart {
    private let shadows = SoftShadow()

    /// The dart, its tip at 0, 0 and its body along x.
    static let outline: CGPath = {
        let long = PointerStyle.long, half = PointerStyle.half
        let corners: [(at: CGPoint, round: CGFloat)] = [(.zero, PointerStyle.tipRound), (CGPoint(x: long, y: -half), PointerStyle.wingRound),
                                                        (CGPoint(x: long - PointerStyle.notch, y: 0), PointerStyle.wingRound), (CGPoint(x: long, y: half), PointerStyle.wingRound)]
        let path = CGMutablePath()
        path.move(to: (corners[3].at + corners[0].at) / 2)
        for (corner, next) in zip(corners, corners.dropFirst() + [corners[0]]) {
            let middle = (corner.at + next.at) / 2
            path.addArc(tangent1End: corner.at, tangent2End: middle, radius: corner.round)
            path.addLine(to: middle)
        }
        path.closeSubpath()
        return path
    }()

    /// The dart with its body lying `turn` from its tip, which is at 0, 0.
    static func outline(turned turn: CGFloat) -> CGPath {
        var turned = CGAffineTransform(rotationAngle: turn)
        return outline.copy(using: &turned) ?? outline
    }

    /// Draws it at a moment, `out` being the way its body lies once it is there. Without its dart only the words are left to go.
    func draw(_ at: PointerTrip.Moment, out: CGPoint, words: PointerWords?, hasDart: Bool = true, opacity: CGFloat = 1, isDark: Bool, in cg: CGContext) {
        guard opacity > 0.01 else { return }
        let bigger = 1 + PointerStyle.bigger * at.high, around = PointerStyle.long + 40
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.translateBy(x: at.tip.x, y: at.tip.y)
        cg.scaleBy(x: bigger, y: bigger)
        layered(opacity, in: (words?.box(out) ?? .zero).insetBy(dx: -40, dy: -40).union(CGRect(x: -around, y: -around, width: around * 2, height: around * 2)), cg) {
            if let words, at.open > 0 { draw(words, out, open: at.open, high: at.high, isDark: isDark, in: cg) }
            if hasDart { drawDart(turned: at.turn, high: at.high, isDark: isDark, in: cg) }
        }
    }

    func drawDart(turned turn: CGFloat, fill: RGB? = nil, high: CGFloat, isDark: Bool, in cg: CGContext) {
        solid(Self.outline(turned: turn), fill ?? PointerStyle.dart[dark: isDark], isYellow: true, high: high, isDark: isDark, in: cg)
    }

    /// The pill grows out and lengthens, uncovering its words: solid from its first frame.
    private func draw(_ words: PointerWords, _ out: CGPoint, open: CGFloat, high: CGFloat, isDark: Bool, in cg: CGContext) {
        let full = words.box(out), cap = PointerStyle.cap, isRight = out.x > 0, done = Ease.out(open), wide = mix(cap * 2, full.width, done)
        let moved = (1 - done) * (isRight ? -PointerStyle.slides : PointerStyle.slides), big = mix(PointerStyle.opensFrom, 1, ramp(Double(open), 0, 0.3))
        let pill = CGRect(x: (isRight ? full.minX : full.maxX - wide) + moved, y: full.minY, width: wide, height: full.height)
        let root = CGPoint(x: isRight ? full.minX : full.maxX, y: out.y > 0 ? full.minY + cap : full.maxY - cap)
        cg.saveGState()
        cg.translateBy(x: root.x, y: root.y)
        cg.scaleBy(x: big, y: big)
        cg.translateBy(x: -root.x, y: -root.y)
        let path = drawPill(pill, PointerStyle.pill[dark: isDark], isYellow: false, high: high, isDark: isDark, in: cg)
        cg.addPath(path)
        cg.clip()
        for (index, line) in words.lines.enumerated() {
            line.draw(at: full.minX + PointerStyle.padding + moved, middle: full.minY + cap + CGFloat(index) * PointerStyle.leading)
        }
        cg.restoreGState()
    }

    @discardableResult
    func drawPill(_ rect: CGRect, _ fill: RGB, isYellow: Bool, high: CGFloat, isDark: Bool, in cg: CGContext) -> CGPath {
        let path = CGPath(roundedRect: rect, cornerWidth: PointerStyle.cap, cornerHeight: PointerStyle.cap, transform: nil)
        solid(path, fill, isYellow: isYellow, high: high, isDark: isDark, in: cg)
        return path
    }

    /// A part of it: its fill, a halo of the canvas's color round it, and a shadow that says how high it is.
    private func solid(_ path: CGPath, _ fill: RGB, isYellow: Bool, high: CGFloat, isDark: Bool, in cg: CGContext) {
        let ring = path.copy(strokingWithWidth: PointerStyle.halo * 2, lineCap: .round, lineJoin: .round, miterLimit: 10), shade = PointerStyle.shade(isDark: isDark, high: high)
        shadows.draw(ring, blur: shade.blur, offset: CGSize(width: 0, height: shade.down), strength: shade.strength, in: cg)
        for (path, color) in [(ring, PointerStyle.haloColor[dark: isDark]), (path, fill)] {
            cg.setFillColor(color.cgColor)
            cg.addPath(path)
            cg.fillPath()
        }
        guard isYellow, !isDark else { return }
        cg.saveGState()
        cg.addPath(path)
        cg.clip()
        cg.setStrokeColor(PointerStyle.rim.cgColor)
        cg.setLineWidth(PointerStyle.rimWidth * 2)
        cg.setLineJoin(.round)
        cg.addPath(path)
        cg.strokePath()
        cg.restoreGState()
    }

    /// Draws what fades as one, its parts not showing through each other.
    func layered(_ opacity: CGFloat, in rect: CGRect, _ cg: CGContext, _ body: () -> Void) {
        guard opacity < 1 else { return body() }
        guard opacity > 0.01 else { return }
        cg.saveGState()
        cg.setAlpha(opacity)
        cg.beginTransparencyLayer(in: rect, auxiliaryInfo: nil)
        body()
        cg.endTransparencyLayer()
        cg.restoreGState()
    }
}
