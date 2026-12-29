import AppKit
import Canvas
import Palette

/// What a board holds, roughly: the outlines of its shapes in their own colors, for the small picture of it a card has. The calendar's own
/// shapes on it aren't in it: the card says what they do.
struct BoardGlimpse {
    struct Mark {
        let path: CGPath
        let bounds: CGRect
        let tint: NSColor?
        /// Holds others (a frame), so it's drawn faint.
        let isHollow: Bool
        /// A line, and no surface.
        let isLine: Bool
    }

    private(set) var marks: [Mark] = []
    private(set) var bounds = CGRect.null

    var isEmpty: Bool { marks.isEmpty }
    /// How tall it is for how wide, to a tenth: what a card is laid out by.
    var shape: CGFloat? { isEmpty ? nil : (min(max(bounds.height / max(bounds.width, 1), 0.1), 10) * 10).rounded() / 10 }

    /// As many shapes as are drawn of a board: more than a picture this small shows apart.
    static let most = 160

    @MainActor
    init(_ records: [AnyShapeRecord], in reading: BoardReading, editor: CanvasEditor) {
        for record in records.prefix(BoardGlimpse.most) {
            guard let geometry = reading.shapes.geometry(of: record.id), !geometry.bounds.isNull, let first = geometry.outline.first else { continue }
            let path = CGMutablePath()
            path.move(to: first)
            for point in geometry.outline.dropFirst() { path.addLine(to: point) }
            if geometry.isClosed { path.closeSubpath() }
            marks.append(Mark(path: path, bounds: geometry.bounds, tint: editor.tint(of: record), isHollow: editor.registry.isContainer(record), isLine: !geometry.isClosed))
            bounds = bounds.union(geometry.bounds)
        }
    }

    /// Draws it in `room`, as large as fits and no larger than `most`, from the top left where it's smaller.
    @MainActor
    func draw(in room: CGRect, on ground: RGB, quiet: Bool, in cg: CGContext) {
        guard !isEmpty, bounds.width > 0 || bounds.height > 0, room.width > 0, room.height > 0 else { return }
        let scale = min(room.width / max(bounds.width, 1), room.height / max(bounds.height, 1), 0.22)
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.translateBy(x: room.midX - size.width / 2, y: room.midY - size.height / 2)
        cg.scaleBy(x: scale, y: scale)
        cg.translateBy(x: -bounds.minX, y: -bounds.minY)
        cg.setLineWidth(1 / scale)
        for mark in marks {
            let ink = BoardGlimpse.ink(mark.tint, on: ground, quiet: quiet)
            cg.addPath(mark.path)
            if mark.isLine {
                cg.setStrokeColor(ink.over(ground, alpha: 0.7).cgColor)
                cg.strokePath()
            } else if mark.isHollow {
                cg.setFillColor(ink.over(ground, alpha: 0.14).cgColor)
                cg.setStrokeColor(ink.over(ground, alpha: 0.5).cgColor)
                cg.drawPath(using: .fillStroke)
            } else {
                cg.setFillColor(ink.cgColor)
                cg.fillPath()
            }
        }
    }

    /// A shape's color in a picture: its own, or a gray, closer to the ground on a card that's quiet.
    @MainActor
    static func ink(_ tint: NSColor?, on ground: RGB, quiet: Bool) -> RGB {
        var own = RGB(white: ground.luminance > 0.18 ? 0.62 : 0.66)
        if let tint = tint.flatMap({ RGB($0.cgColor) }) {
            // Softer than the color is as a line or a symbol: these are surfaces, as a note's paper is.
            var color = OKLCH(tint)
            color.chroma *= 0.7
            own = color.rgb
        }
        return quiet ? own.over(ground, alpha: 0.5) : own
    }
}
