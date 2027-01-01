import Accelerate
import CoreGraphics
import Foundation

/// The shadow of a path as soft as asked, from a small picture of it: nothing in a blur is finer than a third of its spread, so a sample for
/// each of those is enough, and the softer a shadow the less there is to work out. Core Graphics' own (`setShadow`) takes longer the softer
/// it is, and these are up to 190 points soft.
///
/// Laying them down is what costs, as they are large. Core Graphics has a quick way for a picture as it is, whose edges are on whole pixels,
/// and one that takes four to six times as long for any other: so how strong it is is in the picture, not set on the context (`setAlpha`),
/// and it is clipped to the pixels it covers whole.
@MainActor
final class SoftShadow {
    private struct Key: Hashable {
        let path: CGPath
        let spread: CGFloat
        let area: CGRect
        /// Of 255.
        let strength: Int
    }

    /// The pictures drawn last: what is still is drawn from the same ones as the view pans.
    private var kept: [(key: Key, picture: CGImage)] = []
    private static let keeps = 36
    /// The most samples in one: the thin shadow of something large is a little softer than asked, rather than slow.
    private static let most: CGFloat = 40_000

    /// Draws the shadow of `path`, whose blur is `blur` (twice the spread of the curve, as a shadow's is), moved by `offset` and as strong as
    /// `strength`, in the context's units. Only what of it the context shows is worked out.
    func draw(_ path: CGPath, blur: CGFloat, offset: CGSize = .zero, strength: CGFloat, in cg: CGContext) {
        let strength = Int((min(strength, 1) * 255).rounded())
        guard strength > 0, !path.isEmpty else { return }
        let spread = max(blur / 2, 0.5), reach = 3 * spread
        let whole = path.boundingBoxOfPath.insetBy(dx: -reach, dy: -reach)
        // A little past what is shown, so that its edge isn't.
        let shown = whole.intersection(cg.boundingBoxOfClipPath.offsetBy(dx: -offset.width, dy: -offset.height).insetBy(dx: -2, dy: -2))
        guard !shown.isNull, shown.width > 0, shown.height > 0 else { return }
        // All of it unless most is out of sight, so a pan finds it as it was.
        let area = whole.width * whole.height < 4 * shown.width * shown.height ? whole : shown
        let step = max(spread / 3, 1, sqrt(area.width * area.height / Self.most))
        guard let picture = picture(Key(path: path, spread: spread, area: area, strength: strength), step: step) else { return }
        cg.saveGState()
        cg.interpolationQuality = .low
        // A picture's rows are drawn from the top where y goes up; here it goes down.
        cg.translateBy(x: area.minX + offset.width, y: area.minY + offset.height + CGFloat(picture.height) * step)
        cg.scaleBy(x: 1, y: -1)
        let place = CGRect(x: 0, y: 0, width: CGFloat(picture.width) * step, height: CGFloat(picture.height) * step)
        let pixel = cg.convertToUserSpace(CGSize(width: 1, height: 1))
        cg.setShouldAntialias(false)
        cg.clip(to: place.insetBy(dx: abs(pixel.width), dy: abs(pixel.height)))
        cg.draw(picture, in: place)
        cg.restoreGState()
    }

    private func picture(_ key: Key, step: CGFloat) -> CGImage? {
        if let index = kept.lastIndex(where: { $0.key == key }) {
            let found = kept.remove(at: index)
            kept.append(found)
            return found.picture
        }
        guard let picture = Self.blurred(key.path, spread: key.spread, area: key.area, strength: key.strength, step: step) else { return nil }
        if kept.count >= Self.keeps { kept.removeFirst() }
        kept.append((key, picture))
        return picture
    }

    /// Black, `strength` of 255 as opaque as the path's coverage is once blurred: a sample every `step` over `area`, its first row at the
    /// area's top.
    private static func blurred(_ path: CGPath, spread: CGFloat, area: CGRect, strength: Int, step: CGFloat) -> CGImage? {
        let columns = max(Int((area.width / step).rounded(.up)), 1), rows = max(Int((area.height / step).rounded(.up)), 1)
        // The path, as far round the area as reaches into it.
        let reach = max(Int((3 * spread / step).rounded(.up)), 1), wide = columns + 2 * reach, high = rows + 2 * reach
        var cover = [UInt8](repeating: 0, count: wide * high)
        let isDrawn = cover.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            // The picture's first row is the top of what is drawn, y going up.
            context.translateBy(x: 0, y: CGFloat(high))
            context.scaleBy(x: 1 / step, y: -1 / step)
            context.translateBy(x: CGFloat(reach) * step - area.minX, y: CGFloat(reach) * step - area.minY)
            context.setFillColor(gray: 1, alpha: 1)
            context.addPath(path)
            context.fillPath()
            return true
        }
        guard isDrawn else { return nil }
        let curve = (-reach...reach).map { Float(exp(-pow(Double($0) * Double(step) / Double(spread), 2) / 2)) }, sum = curve.reduce(0, +)
        // Along each row, then down each column: a whole row at a time for each sample round it, which a processor does several of at once.
        let solid = cover.map(Float.init), share = Float(strength) / 255
        var along = [Float](repeating: 0, count: columns * high), down = [Float](repeating: 0, count: columns)
        var pixels = [UInt8](repeating: 0, count: columns * rows * 4)
        solid.withUnsafeBufferPointer { solid in
            along.withUnsafeMutableBufferPointer { along in
                for row in 0..<high {
                    for (tap, weight) in curve.enumerated() { add(solid, from: row * wide + tap, times: weight / sum, to: along, from: row * columns, count: columns) }
                }
            }
        }
        along.withUnsafeBufferPointer { along in
            down.withUnsafeMutableBufferPointer { down in
                for row in 0..<rows {
                    down.update(repeating: 0)
                    for (tap, weight) in curve.enumerated() { add(along, from: (row + tap) * columns, times: weight / sum, to: down, from: 0, count: columns) }
                    for column in 0..<columns { pixels[(row * columns + column) * 4 + 3] = UInt8(min(max((down[column] * share).rounded(), 0), 255)) }
                }
            }
        }
        guard let data = CFDataCreate(nil, pixels, pixels.count), let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: columns * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func add(_ values: UnsafeBufferPointer<Float>, from start: Int, times weight: Float, to sums: UnsafeMutableBufferPointer<Float>, from first: Int,
                            count: Int) {
        assert(start >= 0 && start + count <= values.count && first >= 0 && first + count <= sums.count, "a row past the picture's")
        guard let values = values.baseAddress, let sums = sums.baseAddress else { return }
        var weight = weight
        vDSP_vsma(values + start, 1, &weight, sums + first, 1, sums + first, 1, vDSP_Length(count))
    }
}
