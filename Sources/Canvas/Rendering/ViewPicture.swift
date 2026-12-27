import AppKit
import Geometry
import Palette

// What is painted, read back: the whole view as it is now, and what one shape is painted in.

/// How the view that shows the canvas draws, as the host says (`CanvasEditor.viewDisplay`).
@_spi(Host) public struct ViewDisplay {
    public let pixelsPerPoint: CGFloat
    public let appearance: NSAppearance

    public init(pixelsPerPoint: CGFloat, appearance: NSAppearance) {
        self.pixelsPerPoint = pixelsPerPoint
        self.appearance = appearance
    }
}

extension CanvasEditor {
    /// What the canvas shows now, as a picture in the pixels and the colors of the view that shows it: for a plugin that is about to show
    /// another place at once, and draws the one left on its way out (an overlay in `.view`: it slides out, or fades). A frame's drawing, so
    /// take it once, as that begins. Nil with no view (`isOnScreen` says whether anybody sees one), and before it has a size.
    public func pictureOfView() -> CGImage? {
        guard let display = viewDisplay?(), let cg = Self.bitmap(viewportSize, pixelsPerPoint: display.pixelsPerPoint) else { return nil }
        let view = CGRect(origin: .zero, size: viewportSize)
        cg.translateBy(x: 0, y: viewportSize.height)
        cg.scaleBy(x: 1, y: -1)
        display.appearance.performAsCurrentDrawingAppearance { draw(in: cg, bounds: view, dirtyRect: view) }
        return cg.makeImage()
    }

    /// The color most of a part of a shape (`rect`, world units) is painted in, in the colors being drawn in: the paper under a row's words.
    /// What something drawn over the shape goes by (ink that must leave dark words dark on light paper, and light ones light on dark), whatever
    /// the kind and however it came by its color. The shape is drawn alone, in full, into a few pixels: ask as something begins, never each
    /// frame. Nil where it paints nothing, and for a shape that isn't on the board shown.
    public func paper(of id: ShapeID, in rect: CGRect) -> RGB? {
        guard let record = document[id], !record.isOpaque, let definition = registry.definition(for: record.kind), rect.width > 0, rect.height > 0,
              rect.isFinite, let cg = Self.bitmap(Self.paperPixels, pixelsPerPoint: 1) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        cg.scaleBy(x: Self.paperPixels.width / rect.width, y: Self.paperPixels.height / rect.height)
        cg.translateBy(x: -rect.minX, y: -rect.minY)
        let shapes = shapeContext, frame = shownFrame(for: cg, skeletons: false)
        RenderContext(cg: cg, shapes: shapes, isEditing: false, shapeCount: frame.shapeCount, preview: { _, _, _, _ in false }, fileShape: frame.fileShape,
                      lend: frame.lend, shadows: shapeShadows, skeleton: frame.ink, shown: { _, _, _ in false })
            .drawAsFrameDoes(record, by: definition, skeleton: false, customSkeletons: [:])
        NSGraphicsContext.restoreGraphicsState()
        guard let data = cg.data else { return nil }
        // Paper may be shaded, so colors are counted a few levels together, and the most of them averaged.
        var counts: [Int: (count: Int, red: Int, green: Int, blue: Int)] = [:], solid = 0
        for row in 0..<cg.height {
            let pixels = data.advanced(by: row * cg.bytesPerRow).assumingMemoryBound(to: UInt8.self)
            for column in 0..<cg.width {
                let blue = Int(pixels[column * 4]), green = Int(pixels[column * 4 + 1]), red = Int(pixels[column * 4 + 2])
                guard pixels[column * 4 + 3] == 255 else { continue }
                solid += 1
                let sum = counts[(red >> 4) << 8 | (green >> 4) << 4 | (blue >> 4)] ?? (0, 0, 0, 0)
                counts[(red >> 4) << 8 | (green >> 4) << 4 | (blue >> 4)] = (sum.count + 1, sum.red + red, sum.green + green, sum.blue + blue)
            }
        }
        guard solid > 0, let most = counts.values.max(by: { $0.count < $1.count }) else { return nil }
        func level(_ sum: Int) -> Double { Double(sum) / Double(most.count) / 255 }
        return RGB(level(most.red), level(most.green), level(most.blue))
    }

    /// How round the corners of a shape's outline are, in world units: 0 for one that isn't a rounded box.
    public func cornerRadius(of shape: AnyShapeRecord) -> CGFloat {
        let shapes = shapeContext
        guard let outline = registry.indicatorPath(of: shape, in: shapes), let bounds = shapes.geometry(of: shape.id)?.bounds else { return 0 }
        return RoundedBox.of(outline, matching: bounds)?.radius ?? 0
    }

    private static let paperPixels = CGSize(width: 64, height: 16)

    /// An sRGB bitmap of `size` view points, y up: BGRA, premultiplied.
    private static func bitmap(_ size: CGSize, pixelsPerPoint: CGFloat) -> CGContext? {
        let width = Int((size.width * pixelsPerPoint).rounded()), height = Int((size.height * pixelsPerPoint).rounded())
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        cg.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
        return cg
    }
}
