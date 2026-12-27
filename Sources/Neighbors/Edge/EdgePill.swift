import AppKit
import Canvas
import Palette

/// A pill at the view's edge that says which shape is out of it, or on another board, and the way there: what leads it (a neighbor's number,
/// `HopOverlay`; the pinned shape's pin, `PinOverlay`; what another plugin draws, or nothing), the shape's name on one line, and an arrow.
/// The same size at every zoom; where it goes is `EdgeLayout`'s.
@MainActor
public struct EdgePill {
    public enum Lead {
        case none
        case number(Int)
        /// An SF Symbol.
        case symbol(String)
        /// What a plugin draws, about the middle of a square `EdgePill.leadSide` a side.
        case drawn(@MainActor (CGContext) -> Void)
    }

    /// What it's drawn in.
    public struct Look {
        public var fill: NSColor
        public var ink: NSColor
        /// A line round it, inside its edge; nil for none.
        public var edge: NSColor?

        public init(fill: NSColor, ink: NSColor, edge: NSColor? = nil) {
            self.fill = fill
            self.ink = ink
            self.edge = edge
        }
    }

    /// The side of the square a symbol or a plugin's own lead has.
    public nonisolated static let leadSide = EdgeStyle.symbol

    let lead: Lead
    let name: String
    /// Whether it shows a way to the shape: not to one on another board.
    let hasWay: Bool

    public init(lead: Lead, name: String, hasWay: Bool) {
        self.lead = lead
        self.name = name
        self.hasWay = hasWay
    }

    public var size: CGSize {
        let way = hasWay ? EdgeStyle.spacing + EdgeStyle.pointer : 0
        return CGSize(width: EdgeStyle.padding * 2 + leadRoom + width(of: line(.black)) + way, height: EdgeStyle.height)
    }

    /// Draws it in `rect` with its way at `angle`.
    public func draw(in rect: CGRect, angle: CGFloat?, look: Look, _ cg: CGContext) {
        Self.drawGround(rect, fill: look.fill, edge: look.edge, cg)
        var x = rect.minX + EdgeStyle.padding
        switch lead {
        case .number(let number): Self.draw(number, at: CGPoint(x: x, y: rect.midY), centered: false, look.ink)
        case .symbol(let name): draw(symbol: name, in: CGRect(x: x, y: rect.minY, width: leadWidth, height: rect.height), look.ink)
        case .drawn(let draw):
            cg.saveGState()
            cg.translateBy(x: x + leadWidth / 2, y: rect.midY)
            draw(cg)
            cg.restoreGState()
        case .none: break
        }
        x += leadRoom
        let words = line(look.ink), height = words.size().height
        words.draw(with: CGRect(x: x, y: rect.midY - height / 2, width: width(of: words), height: height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        guard let angle else { return }
        // The way to it: a line and its head, turned.
        let half = EdgeStyle.pointer / 2
        cg.saveGState()
        cg.translateBy(x: rect.maxX - EdgeStyle.padding - half, y: rect.midY)
        cg.rotate(by: angle)
        cg.move(to: CGPoint(x: -half, y: 0))
        cg.addLine(to: CGPoint(x: half, y: 0))
        cg.move(to: CGPoint(x: 0, y: -half * 0.8))
        cg.addLine(to: CGPoint(x: half, y: 0))
        cg.addLine(to: CGPoint(x: 0, y: half * 0.8))
        cg.setStrokeColor(look.ink.cgColor)
        cg.setLineWidth(EdgeStyle.pointerLine)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        cg.strokePath()
        cg.restoreGState()
    }

    /// What a pill and a number's badge stand on: a capsule in `fill`, told from what it lies on by a halo and a shadow.
    static func drawGround(_ rect: CGRect, fill: NSColor, edge: NSColor? = nil, _ cg: CGContext) {
        func capsule(_ rect: CGRect) -> CGPath {
            CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2, transform: nil)
        }
        cg.saveGState()
        // Core Graphics takes a shadow's offset with y up, in a flipped view too.
        cg.setShadow(offset: CGSize(width: 0, height: -EdgeStyle.shadowDrop), blur: EdgeStyle.shadowBlur, color: CGColor(gray: 0, alpha: EdgeStyle.shadow))
        cg.addPath(capsule(rect.insetBy(dx: -EdgeStyle.halo, dy: -EdgeStyle.halo)))
        cg.setFillColor(EdgeStyle.haloColor.cgColor)
        cg.fillPath()
        cg.restoreGState()
        cg.addPath(capsule(rect))
        cg.setFillColor(fill.cgColor)
        cg.fillPath()
        guard let edge else { return }
        cg.addPath(capsule(rect.insetBy(dx: EdgeStyle.edge / 2, dy: EdgeStyle.edge / 2)))
        cg.setStrokeColor(edge.cgColor)
        cg.setLineWidth(EdgeStyle.edge)
        cg.strokePath()
    }

    /// A digit, its middle or its left end at `point`.
    static func draw(_ number: Int, at point: CGPoint, centered: Bool, _ ink: NSColor) {
        let digit = "\(number)" as NSString, words: [NSAttributedString.Key: Any] = [.font: EdgeStyle.digitFont, .foregroundColor: ink]
        let size = digit.size(withAttributes: words)
        digit.draw(at: CGPoint(x: centered ? point.x - size.width / 2 : point.x, y: point.y - size.height / 2), withAttributes: words)
    }

    private var leadWidth: CGFloat {
        switch lead {
        case .number(let number): ("\(number)" as NSString).size(withAttributes: [.font: EdgeStyle.digitFont]).width
        case .symbol, .drawn: EdgeStyle.symbol
        case .none: 0
        }
    }

    /// What it leads with, and the gap to its name.
    private var leadRoom: CGFloat { leadWidth == 0 ? 0 : leadWidth + EdgeStyle.spacing }

    private func draw(symbol name: String, in rect: CGRect, _ ink: NSColor) {
        let look = NSImage.SymbolConfiguration(pointSize: EdgeStyle.symbolPoint, weight: .semibold).applying(NSImage.SymbolConfiguration(paletteColors: [ink]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(look) else { return }
        let size = image.size
        image.draw(in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height), from: .zero,
                   operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private func line(_ ink: NSColor) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: name.split(whereSeparator: \.isNewline).first.map(String.init) ?? "",
                                  attributes: [.font: EdgeStyle.nameFont, .foregroundColor: ink, .paragraphStyle: paragraph])
    }

    private func width(of line: NSAttributedString) -> CGFloat { min(ceil(line.size().width), EdgeStyle.mostName) }
}
