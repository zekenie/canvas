import CoreGraphics
import Geometry

/// The line a container's contents stand in, one under another (`ShapeContaining.contentLine`), in world units: how far apart, how far
/// in from the container's sides, and how big the line is with nothing in it. The container is as big as its line and what is round it.
public struct ContentLine: Hashable, Sendable {
    /// Between one and what's drawn over the next (its title's pill, `registrar.roomOver`), or the next itself.
    public var gap: CGFloat
    /// Between the line and the container's sides, past what the container keeps its contents out of (`ShapeContaining.contentInsets`).
    public var edges: ContentInsets
    /// How wide a shape made in the line is (`FitsLines`), and the least the line is.
    public var width: CGFloat
    /// The least tall the line is: an empty one's.
    public var leastHeight: CGFloat

    public init(gap: CGFloat, edges: ContentInsets, width: CGFloat, leastHeight: CGFloat) {
        self.gap = gap
        self.edges = edges
        self.width = width
        self.leastHeight = leastHeight
    }
}

extension ContentLine {
    /// One thing in the line, as the line sees it: how big it is laid out, and how far above it something of its own is drawn.
    public struct Item: Hashable, Sendable {
        public var size: CGSize
        public var over: CGFloat

        public init(size: CGSize, over: CGFloat = 0) {
            self.size = size
            self.over = over
        }
    }

    /// Where `items` stand, first to last, and how big their container is for it, both from the container's top left corner.
    /// `insets` is what it keeps its contents out of.
    public func laidOut(_ items: [Item], inside insets: ContentInsets = .none) -> (frames: [CGRect], container: CGSize) {
        let left = insets.left + edges.left, top = insets.top + edges.top
        var frames: [CGRect] = [], bottom = top
        for item in items {
            let start = (frames.isEmpty ? top : bottom + gap) + item.over
            frames.append(CGRect(origin: CGPoint(x: left, y: start), size: item.size))
            bottom = start + item.size.height
        }
        let widest = items.reduce(width) { max($0, $1.size.width) }
        return (frames, CGSize(width: left + widest + edges.right + insets.right,
                               height: max(bottom, top + leastHeight) + edges.bottom + insets.bottom))
    }
}

/// A place in a line: in the container that keeps it, just after a shape there, or first.
public struct LineSpot: Hashable, Sendable {
    public var container: ShapeID
    public var after: ShapeID?

    public init(in container: ShapeID, after shape: ShapeID? = nil) {
        self.container = container
        after = shape
    }
}

/// A line as it stands on a board: what's in it, first to last, and where (world units). What says where something let go on it goes,
/// where the mark for that is drawn, and where one made in it is put down, so the three never differ.
@MainActor
public struct StandingLine {
    public let line: ContentLine
    /// What's in it, first to last, but what it was asked to leave out.
    public let ids: [ShapeID]
    /// The frames of those, as they are laid out.
    public let frames: [CGRect]
    /// Where the container keeps its contents.
    let room: CGRect

    /// The line in `container`, less what's in `leaving`; nil for a shape that keeps none.
    init?(in container: AnyShapeRecord, leaving: Set<ShapeID> = [], reading context: ShapeContext) {
        let registry = context.registry
        guard let line = registry.contentLine(of: container), let room = registry.contentRoom(of: container) else { return nil }
        var ids: [ShapeID] = [], frames: [CGRect] = []
        for id in context.contents(of: container.id).reversed() where !leaving.contains(id) {
            guard let frame = context.frame(of: id) else { continue }
            ids.append(id)
            frames.append(frame)
        }
        (self.line, self.room, self.ids, self.frames) = (line, room, ids, frames)
    }

    /// How many stand before something whose middle is at `y`: it goes after those whose own middle it is below.
    func place(ofMiddle y: CGFloat) -> Int { frames.count { $0.midY < y } }

    /// The height between the one before `place` and the one there, half the gap from the first: the line's top for the first place.
    func seam(at place: Int) -> CGFloat {
        guard place > 0, !frames.isEmpty else { return room.minY + line.edges.top - line.gap / 2 }
        return frames[min(place, frames.count) - 1].maxY + line.gap / 2
    }

    /// The mark for a place in the line, across it at its seam.
    func mark(at place: Int) -> (from: CGPoint, to: CGPoint) {
        let y = seam(at: place)
        return (CGPoint(x: room.minX + line.edges.left, y: y), CGPoint(x: room.maxX - line.edges.right, y: y))
    }

    /// Where the middle of one put down after `id` goes (first, for nil, or for one that isn't in it).
    public func middle(after id: ShapeID?) -> CGPoint {
        CGPoint(x: room.minX + line.edges.left + line.width / 2, y: seam(at: id.flatMap(ids.firstIndex(of:)).map { $0 + 1 } ?? 0))
    }
}

extension ShapeContext {
    /// What stands in a container that keeps its contents in a line (`ShapeContaining.contentLine`), first to last; nil for any other shape.
    public func line(in container: ShapeID) -> StandingLine? { shape(container).flatMap { StandingLine(in: $0, reading: self) } }

    /// The container a shape is in, where it keeps its contents in a line; nil in any other, and on the board directly.
    public func lineHolder(of id: ShapeID) -> ShapeID? {
        container(of: id).flatMap { holder in shape(holder).flatMap { registry.contentLine(of: $0) } == nil ? nil : holder }
    }
}

extension Registry {
    /// How a container keeps its contents in a line (`ShapeContaining.contentLine`); nil for one that doesn't, and for no container.
    public func contentLine(of container: AnyShapeRecord) -> ContentLine? {
        guard liningKinds.contains(container.kind), !container.isOpaque else { return nil }
        return contentLine(of: container.kind)
    }

    /// Whether something can be put down on a shape wherever there is room: not on a container that keeps its contents in a line, which
    /// takes what is dropped on it or put in it by name, and is in the way of all else.
    public func isRegion(_ shape: AnyShapeRecord) -> Bool { contentLine(of: shape) == nil }

    /// The line a kind keeps its contents in (`ShapeContaining.contentLine`), for what lays one out before there is a shape.
    public func contentLine(of kind: ShapeKind) -> ContentLine? { (definition(for: kind) as? any ShapeContaining)?.contentLine }

    /// Where a container of a kind that keeps a line stands `items`, first to last, and how big it is for it (`ContentLine.laidOut`), clear
    /// of what it keeps its contents out of; nil for a kind that keeps none.
    public func laidOut(_ items: [ContentLine.Item], inLineOf kind: ShapeKind) -> (frames: [CGRect], container: CGSize)? {
        contentLine(of: kind)?.laidOut(items, inside: contentInsets(of: kind))
    }

    /// A shape as it is in a line it comes into, where its kind has a size for one (`FitsLines`), about the middle it had, so it goes to its
    /// place in the line from where it was seen; as it is for any other kind, and for a shape kept aside.
    public func fitted(_ record: AnyShapeRecord, to line: ContentLine) -> AnyShapeRecord {
        guard let fitter = lineFitters[record.kind], !record.isOpaque, let box = record.box else { return record }
        var fitted = record
        fitter.erasedFit(&fitted, to: line)
        if let size = fitted.box?.size, size != box.size { fitted.box = CGRect(center: CGPoint(x: box.midX, y: box.midY), size: size) }
        return fitted
    }

    /// How far above a shape's box something of its own is drawn (`registrar.roomOver`), in world units at 100%: the farthest any
    /// plugin says, 0 for none.
    public func roomOver(_ shape: AnyShapeRecord, in context: ShapeContext) -> CGFloat {
        roomsOver.reduce(0) { max($0, $1(shape, context)) }
    }
}
