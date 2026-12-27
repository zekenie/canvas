import AppKit
import CanvasTesting
import CoreGraphics
import Neighbors
import TestKit

// The pill at the view's edge as another plugin draws one (`EdgePill`): what leads it, its name and the way there.

/// A pill drawn alone on gray at (10, 10), read a pixel a point.
@MainActor private func picture(of pill: EdgePill, angle: CGFloat?, look: EdgePill.Look) throws -> (NSBitmapImageRep, CGRect) {
    let rect = CGRect(origin: CGPoint(x: 10, y: 10), size: pill.size)
    let rep = try require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(rect.maxX) + 10, pixelsHigh: Int(rect.maxY) + 10, bitsPerSample: 8, samplesPerPixel: 4,
                                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    let context = try require(NSGraphicsContext(bitmapImageRep: rep)), cg = context.cgContext
    cg.translateBy(x: 0, y: CGFloat(rep.pixelsHigh))
    cg.scaleBy(x: 1, y: -1)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    cg.setFillColor(CGColor(gray: 0.5, alpha: 1))
    cg.fill(CGRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh))
    pill.draw(in: rect, angle: angle, look: look, cg)
    NSGraphicsContext.restoreGraphicsState()
    return (rep, rect)
}

@MainActor let edgePillTests = Suite("Neighbors: a pill at the view's edge", [
    test("it is as wide as what leads it, its name and its way need, a long name cut short; what a plugin draws leads it in the plugin's own colors") {
        let look = EdgePill.Look(fill: .white, ink: .black)
        @MainActor func size(_ lead: EdgePill.Lead, _ name: String = "orders", hasWay: Bool = true) -> CGSize { EdgePill(lead: lead, name: name, hasWay: hasWay).size }
        let plain = size(.none)
        expect(size(.drawn { _ in }).width > plain.width, "room for the lead")
        expectEqual(size(.drawn { _ in }).width, size(.symbol("pin.fill")).width, "as much as a symbol has")
        expect(size(.none, hasWay: false).width < plain.width, "none for a way there isn't")
        expectEqual(size(.none, String(repeating: "a long name ", count: 40)).width, size(.none, String(repeating: "a long name ", count: 80)).width)

        // A red square leads one: it stands in the pill, before the name, in the middle of its height.
        var drew = 0
        let pill = EdgePill(lead: .drawn { cg in
            drew += 1
            cg.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            cg.fill(CGRect(x: -4, y: -4, width: 8, height: 8))
        }, name: "orders", hasWay: true)
        let (rep, rect) = try picture(of: pill, angle: 0, look: look)
        expectEqual(drew, 1)
        var red: [CGPoint] = []
        for x in Int(rect.minX)..<Int(rect.maxX) { for y in Int(rect.minY)..<Int(rect.maxY) {
            let color = pixel(rep, at: CGPoint(x: x, y: y), scale: 1)
            if color[0] > 200, color[1] < 80, color[2] < 80 { red.append(CGPoint(x: x, y: y)) }
        } }
        expect(red.count >= 49 && red.count <= 64, "\(red.count)")
        expect(red.allSatisfy { $0.x < rect.minX + 24 && abs($0.y + 0.5 - rect.midY) <= 4.5 }, "\(red.first ?? .zero) in \(rect)")
        // The rest of it is the fill, with the way's black line at its end.
        expect(pixel(rep, at: CGPoint(x: rect.minX + 5, y: rect.midY), scale: 1)[0] > 240)
        let way = (Int(rect.maxX) - 18..<Int(rect.maxX) - 8).map { pixel(rep, at: CGPoint(x: $0, y: Int(rect.midY)), scale: 1)[0] }
        expect((way.min() ?? 255) < 90, "\(way)")
        let (still, _) = try picture(of: pill, angle: nil, look: look)
        let none = (Int(rect.maxX) - 18..<Int(rect.maxX) - 8).map { pixel(still, at: CGPoint(x: $0, y: Int(rect.midY)), scale: 1)[0] }
        expect((none.min() ?? 0) > 240, "no way drawn to one on another board: \(none)")
    },
    test("those for other boards stand side by side along the bottom, first to last, in the middle, moved for what is in the way, as many as fit") {
        let view = CGRect(x: 0, y: 0, width: 600, height: 400), sizes = [100, 60, 140].map { CGSize(width: $0, height: 24) }
        let row = EdgeLayout.row(sizes, in: view, clearOf: [])
        expectEqual(row.map(\.size), sizes)
        expectEqual(row.map(\.maxY), [388, 388, 388])
        expectEqual(row.reduce(CGRect.null) { $0.union($1) }.midX, 300)
        for (one, next) in zip(row, row.dropFirst()) { expectEqual(next.minX - one.maxX, 6) }
        // A corner that is covered, and one that isn't as low as they are.
        let corner = CGRect(x: 0, y: 300, width: 200, height: 100), above = CGRect(x: 300, y: 300, width: 200, height: 50)
        let moved = EdgeLayout.row(sizes, in: view, clearOf: [corner, above])
        expectEqual(moved.first?.minX, 206)
        expectEqual(moved.map(\.size), sizes)
        expectEqual(EdgeLayout.row(sizes, in: view, clearOf: [CGRect(x: 0, y: 300, width: 400, height: 100)]).map(\.size), Array(sizes.prefix(2)))
        expectEqual(EdgeLayout.row(sizes, in: view, clearOf: [view]).count, 1, "the first, over what is there")
        expectEqual(EdgeLayout.row([], in: view, clearOf: []), [])
        // One alone is where a pill for a shape on another board is.
        var occupied = [corner]
        expectEqual(EdgeLayout.place(sizes[2], for: nil, in: view, clearOf: &occupied).rect, EdgeLayout.row([sizes[2]], in: view, clearOf: [corner]).first)
    },
])
