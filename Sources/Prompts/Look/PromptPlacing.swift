import Canvas
import Connections
import CoreGraphics

/// Where another prompt goes. Skills stand on the left with their prompts in a column, so that an arrow of a skill runs through no card on its
/// way to one, nor under one on its way to another.
@MainActor
struct PromptPlacing {
    let editor: CanvasEditor
    /// What the arrows of its skills start at, from the top.
    let ends: [ShapeID]
    /// The prompt, where it's on the board already.
    var moving: ShapeID?

    /// Another beside `first`: where it was put, to the right, if no arrow is crossed there, else under it.
    func place(_ offered: CGRect, beside first: CGRect) -> CGRect {
        offered.minX >= first.maxX && inTheWay(of: offered, around: first).isEmpty ? offered : place(offered.size, under: first)
    }

    /// One a skill's Try It makes: to its right, if that's clear and no arrow is crossed there, else under the topmost prompt there.
    func place(_ offered: CGRect, rightOf skill: CGRect) -> CGRect {
        guard editor.clearSpot(offered, around: skill) != offered || !inTheWay(of: offered, around: skill).isEmpty else { return offered }
        let there = editor.shapeContext.shapes(touching: offered.insetBy(dx: 0, dy: -PromptStyle.roomKeptBelow)).filter { $0.kind == PromptCard.kind }
            + lines(over: offered).compactMap { editor.document[$0.to] }
        let column = there.compactMap { editor.shapeContext.frame(of: $0) }.filter { $0.minX > skill.maxX }
        guard let first = column.min(by: { $0.minY < $1.minY }) else { return place(from: offered, around: skill) }
        return place(offered.size, under: first)
    }

    /// Under a card, left sides in line, below whatever is in the way.
    func place(_ size: CGSize, under first: CGRect) -> CGRect {
        place(from: CGRect(origin: CGPoint(x: first.minX, y: first.maxY + PromptStyle.roomKeptBelow), size: size), around: first)
    }

    private func place(from start: CGRect, around card: CGRect) -> CGRect {
        let nearest = editor.clearSpot(start, around: card, passing: moving)
        var spot = nearest
        while let lowest = inTheWay(of: spot, around: card).map(\.maxY).max() {
            // Under it, and further where its arrow, which turns before it gets there, still runs through it: but not off out of sight.
            spot.origin.y = max(lowest, spot.minY) + PromptStyle.roomKeptBelow
            spot = editor.clearSpot(spot, around: card, passing: moving)
            guard spot.minY - nearest.minY <= PromptStyle.placedWithin else { return nearest }
        }
        return spot
    }

    /// The cards its arrows would cross were it at `spot`, and what it would lie over of its skills' others. What an arrow starts in isn't in its
    /// way, nor what `card` is in.
    private func inTheWay(of spot: CGRect, around card: CGRect) -> [CGRect] {
        ends.enumerated().flatMap { place, end -> [CGRect] in
            // Each comes in at a place of its own, one under another.
            guard let from = editor.document[end], let start = editor.shapeContext.frame(of: from),
                  let line = line(from: from, to: spot.offsetBy(dx: 0, dy: CGFloat(place) * PromptStyle.arrowStep)) else { return [] }
            return editor.shapeContext.shapes(touching: line.boundingBoxOfPath).compactMap { record in
                guard record.id != end, record.id != moving, let frame = editor.shapeContext.frame(of: record),
                      !frame.contains(start), !start.contains(frame), frame == card || !frame.contains(card),
                      line.intersects(CGPath(rect: frame, transform: nil)) else { return nil }
                return frame
            }
        } + lines(over: spot).map(\.rect)
    }

    /// Its skills' arrows to other prompts that a card at `spot` would lie over, and where.
    private func lines(over spot: CGRect) -> [(to: ShapeID, rect: CGRect)] {
        let area = CGPath(rect: spot, transform: nil)
        return editor.shapeContext.shapes(touching: spot).compactMap { record in
            guard let joined = editor.registry.connectionEnds(of: record), ends.contains(joined.from), joined.to != moving,
                  let over = drawn(record, in: editor.shapeContext)?.intersection(area), !over.isEmpty else { return nil }
            return (joined.to, over.boundingBoxOfPath)
        }
    }

    /// The line of an arrow from a skill, or a pill for one, to a prompt at `frame`, as wide as is kept clear of it.
    private func line(from end: AnyShapeRecord, to frame: CGRect) -> CGPath? {
        let registry = editor.registry, prompt = AnyShapeRecord(ShapeRecord(PromptCard(frame: frame)))
        let apart = ShapeContext(document: CanvasDocument(shapes: [end, prompt]), registry: registry)
        guard let arrow = registry.connection(ConnectionRequest(from: end.id, to: prompt.id, channel: SkillTry.id), in: apart) else { return nil }
        return drawn(arrow, in: ShapeContext(document: CanvasDocument(shapes: [end, prompt, arrow]), registry: registry))
    }

    private func drawn(_ arrow: AnyShapeRecord, in context: ShapeContext) -> CGPath? {
        (editor.registry.strokes(of: arrow, in: context)?.line ?? editor.registry.indicatorPath(of: arrow, in: context))?
            .copy(strokingWithWidth: PromptStyle.arrowRoom * 2, lineCap: .butt, lineJoin: .round, miterLimit: 1)
    }
}
