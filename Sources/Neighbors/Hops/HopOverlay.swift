import AppKit
import Canvas
import Palette

/// The numbers over the board (`HopState.marks`), the same size at every zoom.
struct HopOverlay: CanvasOverlay {
    var space: OverlaySpace { .view }

    func draw(in context: OverlayContext) {
        for mark in context.editor.hops?.marks ?? [] { draw(mark, context.cg) }
    }

    private func draw(_ mark: HopMark, _ cg: CGContext) {
        let hop = mark.hop
        let fill = hop.color.cgColor
        let ink: RGB = RGB(fill).map { RGB.white.contrast(with: $0) >= RGB.black.contrast(with: $0) * HopStyle.whiteFavored } == true ? .white : .black
        let radius = mark.rect.height / 2
        func capsule(_ rect: CGRect) -> CGPath {
            CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2, transform: nil)
        }
        cg.saveGState()
        // Core Graphics takes a shadow's offset with y up, in a flipped view too.
        cg.setShadow(offset: CGSize(width: 0, height: -HopStyle.shadowDrop), blur: HopStyle.shadowBlur, color: CGColor(gray: 0, alpha: HopStyle.shadow))
        cg.addPath(capsule(mark.rect.insetBy(dx: -HopStyle.halo, dy: -HopStyle.halo)))
        cg.setFillColor(HopStyle.haloColor.cgColor)
        cg.fillPath()
        cg.restoreGState()
        cg.addPath(capsule(mark.rect))
        cg.setFillColor(fill)
        cg.fillPath()

        let digit = "\(hop.number)" as NSString, words: [NSAttributedString.Key: Any] = [.font: HopStyle.digitFont, .foregroundColor: NSColor(ink)]
        let size = digit.size(withAttributes: words)
        guard mark.isDocked else {
            digit.draw(at: CGPoint(x: mark.rect.midX - size.width / 2, y: mark.rect.midY - size.height / 2), withAttributes: words)
            return
        }
        var x = mark.rect.minX + HopStyle.dockPadding
        digit.draw(at: CGPoint(x: x, y: mark.rect.midY - size.height / 2), withAttributes: words)
        x += size.width + HopStyle.dockSpacing
        let name = Self.name(of: hop, NSColor(ink)), width = Self.width(of: name), height = name.size().height
        name.draw(with: CGRect(x: x, y: mark.rect.midY - height / 2, width: width, height: height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        guard let angle = mark.angle else { return }
        // The way to it: a line and its head, turned.
        let half = HopStyle.pointer / 2
        cg.saveGState()
        cg.translateBy(x: mark.rect.maxX - HopStyle.dockPadding - half, y: mark.rect.minY + radius)
        cg.rotate(by: angle)
        cg.move(to: CGPoint(x: -half, y: 0))
        cg.addLine(to: CGPoint(x: half, y: 0))
        cg.move(to: CGPoint(x: 0, y: -half * 0.8))
        cg.addLine(to: CGPoint(x: half, y: 0))
        cg.addLine(to: CGPoint(x: 0, y: half * 0.8))
        cg.setStrokeColor(ink.cgColor)
        cg.setLineWidth(HopStyle.pointerLine)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        cg.strokePath()
        cg.restoreGState()
    }

    private static func name(of hop: Hop, _ color: NSColor) -> NSAttributedString {
        let line = NSMutableParagraphStyle()
        line.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: hop.name.split(whereSeparator: \.isNewline).first.map(String.init) ?? "",
                                  attributes: [.font: HopStyle.nameFont, .foregroundColor: color, .paragraphStyle: line])
    }

    private static func width(of name: NSAttributedString) -> CGFloat { min(ceil(name.size().width), HopStyle.mostName) }

    /// The pill's size, one on another board's with no way to show.
    static func dockSize(of hop: Hop) -> CGSize {
        let digit = ("\(hop.number)" as NSString).size(withAttributes: [.font: HopStyle.digitFont]).width
        let way = hop.isElsewhere ? 0 : HopStyle.dockSpacing + HopStyle.pointer
        return CGSize(width: HopStyle.dockPadding * 2 + digit + HopStyle.dockSpacing + width(of: name(of: hop, .black)) + way, height: HopStyle.badge)
    }
}
