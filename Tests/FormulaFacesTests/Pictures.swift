import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import TestKit

// The board drawn into a picture, as the canvas draws it, in either appearance.

/// Where the pictures are written, `FACES_PICTURES`: nil writes none.
let picturesDirectory: URL? = ProcessInfo.processInfo.environment["FACES_PICTURES"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }

@MainActor
func picture(_ editor: CanvasEditor, size: CGSize, dark: Bool, scale: CGFloat = 2) throws -> NSBitmapImageRep {
    let rep = try require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    rep.size = size
    let cg = try require(NSGraphicsContext(bitmapImageRep: rep)).cgContext
    // The bitmap's size is in points, so its context is already scaled to its pixels.
    cg.translateBy(x: 0, y: size.height)
    cg.scaleBy(x: 1, y: -1)
    try require(NSAppearance(named: dark ? .darkAqua : .aqua)).performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        let bounds = CGRect(origin: .zero, size: size)
        editor.draw(in: cg, bounds: bounds, dirtyRect: bounds)
        NSGraphicsContext.restoreGraphicsState()
    }
    return rep
}

/// Writes a picture of the editor in both appearances, `name-light.png` and `name-dark.png`, where `FACES_PICTURES` says.
@MainActor
func write(_ name: String, _ editor: CanvasEditor, size: CGSize) throws {
    guard let directory = picturesDirectory else { return }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for dark in [false, true] {
        let rep = try picture(editor, size: size, dark: dark)
        let data = try require(rep.representation(using: .png, properties: [:]), "\(name) has no PNG")
        try data.write(to: directory.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png"))
    }
}
