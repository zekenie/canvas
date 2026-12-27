import CoreGraphics

/// The view left, as it was on screen, over the view ahead: sliding out beside it (`ViewWay.Kind.folds`), or with less motion fading out
/// where it is. A picture, so the board behind it isn't drawn a second time each frame.
@MainActor
struct ViewSeam {
    let picture: CGImage
    let size: CGSize
    /// Nil where it fades out in place.
    let way: ViewWay?

    /// Draws what is left of it some part of the time through, in view points.
    func draw(at part: CGFloat, in cg: CGContext) {
        guard part < 1 else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        guard let way else {
            // Most of it is gone by four fifths of the time.
            let gone = min(max(part / 0.8, 0), 1)
            cg.setAlpha(1 - gone * gone * (3 - 2 * gone))
            draw(at: .zero, in: cg)
            return
        }
        guard let by = way.left(at: part) else { return }
        draw(at: by, in: cg)
    }

    /// By whole pixels, and only its soft edges through a mask: a picture of the whole view between pixels and masked takes ten times as long,
    /// longer than a frame has.
    private func draw(at by: CGVector, in cg: CGContext) {
        let pixels = cg.convertToDeviceSpace(CGPoint(x: by.dx, y: by.dy)), at = cg.convertToUserSpace(CGPoint(x: pixels.x.rounded(), y: pixels.y.rounded()))
        // From its bottom left corner up, as images and masks are drawn.
        cg.translateBy(x: at.x, y: at.y + size.height)
        cg.scaleBy(x: 1, y: -1)
        cg.interpolationQuality = .low
        cg.setShouldAntialias(false)
        let page = CGRect(origin: .zero, size: size)
        cg.clip(to: page)
        // The edges it leaves by are soft, softer the further it has gone.
        let across = Self.soft(moved: by.dx, along: size.width), down = Self.soft(moved: by.dy, along: size.height)
        let whole = CGRect(x: by.dx < 0 ? 0 : across, y: by.dy < 0 ? down : 0, width: size.width - across, height: size.height - down)
        func draw(_ edges: [CGRect], masked: Bool) {
            guard edges.contains(where: { $0.width > 0 && $0.height > 0 }) else { return }
            cg.saveGState()
            cg.clip(to: edges)
            if masked, let mask = Self.mask(moved: by.dx, along: size.width, isAcross: true) { cg.clip(to: page, mask: mask) }
            if masked, let mask = Self.mask(moved: by.dy, along: size.height, isAcross: false) { cg.clip(to: page, mask: mask) }
            cg.draw(picture, in: page)
            cg.restoreGState()
        }
        draw([whole], masked: false)
        draw([CGRect(x: by.dx < 0 ? whole.maxX : 0, y: 0, width: across, height: size.height),
              CGRect(x: whole.minX, y: by.dy < 0 ? 0 : whole.maxY, width: whole.width, height: down)], masked: true)
    }

    /// How wide the edge that trails is soft: in whole points, for one that is.
    private static func soft(moved: CGFloat, along length: CGFloat) -> CGFloat {
        let soft = min(HighlightsStyle.seam, abs(moved))
        return soft >= 1 && length > 1 ? min(soft.rounded(.up), length) : 0
    }

    /// A line of grays along one side of the picture, white where it shows whole, falling to black at the edge that trails; nil where it
    /// hasn't moved that way.
    private static func mask(moved: CGFloat, along length: CGFloat, isAcross: Bool) -> CGImage? {
        let soft = min(HighlightsStyle.seam, abs(moved))
        guard soft >= 1, length > 1 else { return nil }
        let count = max(Int(length / 2), 2)
        let grays = (0..<count).map { index -> UInt8 in
            let at = (CGFloat(index) + 0.5) / CGFloat(count) * length, inside = (moved < 0 ? length - at : at) / soft
            let shows = min(max(inside, 0), 1)
            return UInt8((shows * shows * (3 - 2 * shows) * 255).rounded())
        }
        return grays.withUnsafeBytes { bytes -> CGImage? in
            guard let data = CFDataCreate(nil, bytes.bindMemory(to: UInt8.self).baseAddress, count), let provider = CGDataProvider(data: data) else { return nil }
            return CGImage(width: isAcross ? count : 1, height: isAcross ? 1 : count, bitsPerComponent: 8, bitsPerPixel: 8,
                           bytesPerRow: isAcross ? count : 1, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }
}
