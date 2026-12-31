import AppKit
import Foundation

/// The folder the pictures of what the kit draws are written in, to be looked at: with `PROMPT_SHOTS=<folder>`, and nothing written without.
let shotsFolder = ProcessInfo.processInfo.environment["PROMPT_SHOTS"].map { URL(filePath: $0, directoryHint: .isDirectory) }

/// Writes a picture (`renderBitmap(h.editor, size:, scale: 2, dark:)`, say) as `<name>.png`.
@MainActor func shoot(_ picture: NSBitmapImageRep, _ name: String) throws {
    guard let shotsFolder else { return }
    try FileManager.default.createDirectory(at: shotsFolder, withIntermediateDirectories: true)
    try picture.representation(using: .png, properties: [:])?.write(to: shotsFolder.appending(path: "\(name).png"))
}

/// A picture at 2x of what `draw` draws, `y` down, on `ground`.
@MainActor func drawing(_ size: CGSize, dark: Bool = false, on ground: NSColor, _ draw: () -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let cg = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    cg.translateBy(x: 0, y: size.height * 2)
    cg.scaleBy(x: 2, y: -2)
    NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        ground.setFill()
        CGRect(origin: .zero, size: size).fill()
        draw()
        NSGraphicsContext.restoreGraphicsState()
    }
    return rep
}
