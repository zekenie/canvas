import AppKit
import CoreText
import Palette

/// What a card in a slot draws, laid out: lines of text set and cut to their room and symbols, each where it goes from the card's top left corner. Made once
/// for what the card says and its size (`SlotCard.sheet`), and drawn as it is every frame after.
@MainActor
struct SlotSheet {
    private enum Piece {
        case text(CTLine, at: CGPoint)
        case symbol(SlotSymbol, CGRect)
    }

    private var pieces: [Piece] = []
    /// Where its name is, from the card's top left corner; nil for one with none.
    private(set) var name: CGRect?

    /// One line from `start`, its middle at `middle`, ending in "…" where it's wider than `room`. The name's place is kept (`name`).
    mutating func words(_ text: String, _ font: NSFont, _ ink: RGB, at start: CGFloat, middle: CGFloat, room: CGFloat, isName: Bool = false) {
        guard room > 0, let set = Self.set(text, font, ink, room: room) else { return }
        pieces.append(.text(set.line, at: CGPoint(x: start, y: middle + set.drop)))
        let height = font.ascender - font.descender
        if isName { name = CGRect(x: start, y: middle - height / 2, width: set.width, height: height) }
    }

    /// One line ending at `end` and starting no nearer than `least`; where it starts.
    mutating func trailing(_ text: String, _ font: NSFont, _ ink: RGB, endingAt end: CGFloat, middle: CGFloat, notBefore least: CGFloat) -> CGFloat {
        guard end > least, let set = Self.set(text, font, ink, room: end - least) else { return end }
        pieces.append(.text(set.line, at: CGPoint(x: end - set.width, y: middle + set.drop)))
        return end - set.width
    }

    mutating func symbol(_ symbol: String, _ ink: RGB, _ size: CGFloat, at middle: CGPoint) {
        guard let symbol = SlotSymbol.named(symbol, ink, size) else { return }
        let fit = min(1, SlotStyle.widestMark / symbol.size.width), width = symbol.size.width * fit, height = symbol.size.height * fit
        pieces.append(.symbol(symbol, CGRect(x: middle.x - width / 2, y: middle.y - height / 2, width: width, height: height)))
    }

    /// A line cut to `room`: how wide it is, and how far its baseline is under its middle, by the font's own height, so words in another script stand
    /// where the rest do.
    private static func set(_ text: String, _ font: NSFont, _ ink: RGB, room: CGFloat) -> (line: CTLine, width: CGFloat, drop: CGFloat)? {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink.cgColor]
        let full = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes)), drop = (font.ascender + font.descender) / 2
        let width = self.width(full)
        guard width > room else { return (full, width, drop) }
        let dots = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
        return CTLineCreateTruncatedLine(full, Double(room), .end, dots).map { ($0, self.width($0), drop) }
    }

    private static func width(_ line: CTLine) -> CGFloat { CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) }

    /// Draws it with the card's corner at `origin`: everything is where it was laid out, nothing measured.
    func draw(at origin: CGPoint, in cg: CGContext) {
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.translateBy(x: origin.x, y: origin.y)
        cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for piece in pieces {
            switch piece {
            case .text(let line, let place):
                cg.textPosition = place
                CTLineDraw(line, cg)
            case .symbol(let symbol, let rect):
                symbol.draw(in: rect, cg)
            }
        }
    }
}

/// An SF Symbol in one ink, made once each, and kept as pixels: AppKit works a symbol out again each time it draws it, which would be most of what a card of
/// ten lines costs a frame. What's cut out of one (the cross in a filled circle) shows the paper.
@MainActor
final class SlotSymbol {
    private struct Key: Hashable {
        let name: String
        let ink: RGB
        let size: CGFloat
    }

    /// How many are kept, of the inks a person or a formula can choose among them, before the lot is let go.
    private static let capacity = 512
    private static var kept: [Key: SlotSymbol] = [:]

    static func named(_ name: String, _ ink: RGB, _ size: CGFloat) -> SlotSymbol? {
        let key = Key(name: name, ink: ink, size: size)
        if let symbol = kept[key] { return symbol }
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: .medium)) else { return nil }
        if kept.count >= capacity { kept.removeAll(keepingCapacity: true) }
        let symbol = SlotSymbol(image, ink)
        kept[key] = symbol
        return symbol
    }

    private let image: NSImage
    private let ink: RGB
    /// By how many pixels a point.
    private var pixels: [CGFloat: CGImage] = [:]
    var size: CGSize { image.size }

    private init(_ image: NSImage, _ ink: RGB) {
        self.image = image
        self.ink = ink
    }

    /// At the next power of two up from what it's drawn at, so zooming makes a few and no more.
    func draw(in rect: CGRect, _ cg: CGContext) {
        let device = cg.userSpaceToDeviceSpaceTransform, scale = max(hypot(device.a, device.b), hypot(device.c, device.d))
        guard scale.isFinite, scale > 0, rect.width > 0, rect.height > 0 else { return }
        let density = max(min(16, exp2(ceil(log2(scale) - 0.01))), 1 / 8)
        guard let bitmap = pixels[density] ?? bitmap(at: density) else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        // The card's y goes down, and an image's up.
        cg.translateBy(x: rect.minX, y: rect.maxY)
        cg.scaleBy(x: 1, y: -1)
        cg.interpolationQuality = .high
        cg.draw(bitmap, in: CGRect(origin: .zero, size: rect.size))
    }

    private func bitmap(at density: CGFloat) -> CGImage? {
        let width = max(1, Int((size.width * density).rounded(.up))), height = max(1, Int((size.height * density).rounded(.up)))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let whole = CGRect(x: 0, y: 0, width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(in: whole)
        NSGraphicsContext.restoreGraphicsState()
        context.setBlendMode(.sourceIn)
        context.setFillColor(ink.cgColor)
        context.fill(whole)
        let bitmap = context.makeImage()
        pixels[density] = bitmap
        return bitmap
    }
}
