import AppKit
@_spi(Host) import Canvas
import CoreGraphics
import Geometry

/// Shapes merged as a test says (`ShapeMerging`), as Arrows merges the arrows of a board seen from afar: those `leftOut`, and `lines`, each
/// drawn for some of them, solid red. What the core, the selection and the window make of merged shapes is held over it, with no arrow.
@MainActor
public final class Merges {
    /// A line drawn for `shapes`, straight from `start` to `end`, over a container or over none.
    public struct Line {
        public var shapes: [ShapeID]
        public var start: CGPoint
        public var end: CGPoint
        public var over: ShapeID?
        public var title: String

        public init(_ shapes: [ShapeID], from start: CGPoint, to end: CGPoint, over container: ShapeID? = nil, title: String = "Line") {
            self.shapes = shapes
            self.start = start
            self.end = end
            over = container
            self.title = title
        }

        @MainActor var merged: MergedShapes {
            let path = CGMutablePath(), title = title
            path.move(to: start)
            path.addLine(to: end)
            return MergedShapes(shapes: shapes, path: path, width: Merges.width, title: title)
        }
    }

    /// How wide a line is drawn, in view points, and how far from it a point is still on it.
    public static let width: CGFloat = 6
    public static let reach: CGFloat = 5

    public var leftOut: Set<ShapeID> = []
    public var lines: [Line] = []
    /// How strong shapes drawn as themselves are, those under 1.
    public var opacities: [ShapeID: CGFloat] = [:]
    /// The shapes each container is seen as.
    public var seenAs: [ShapeID: [ShapeID]] = [:]
    /// Whether every shape is drawn as itself, whatever the rest says.
    public var isOff = false
    /// What it was asked to draw, in order, since a test last emptied it: over which container, and how strong.
    public var asked: [Asked] = []

    public struct Asked: Equatable {
        public let container: ShapeID?
        public let opacity: CGFloat
        public init(_ container: ShapeID?, _ opacity: CGFloat = 1) {
            self.container = container
            self.opacity = opacity
        }
    }

    public init() {}

    /// Leaves out every shape a line stands for, and draws the lines.
    public func merge(_ lines: [Line]) {
        self.lines = lines
        leftOut = Set(lines.flatMap(\.shapes))
    }
}

extension Merges: ShapeMerging {
    public func leavesOut(_ id: ShapeID) -> Bool { leftOut.contains(id) }
    public func opacity(of id: ShapeID, at point: CGPoint) -> CGFloat { opacities[id] ?? 1 }

    public func merged(in rect: CGRect) -> [MergedShapes] {
        lines.filter { rect.contains($0.start) || rect.contains($0.end) || !intersections(ofSegmentFrom: $0.start, to: $0.end, withPolygon: rect.polygon).isEmpty }
            .map(\.merged)
    }

    public func merged(at point: CGPoint) -> MergedShapes? {
        lines.last { distanceToSegment(from: point, $0.start, $0.end) <= Self.reach }?.merged
    }

    public func merged(for id: ShapeID) -> MergedShapes? { lines.first { $0.shapes.contains(id) }?.merged }
    public func shapesSeen(as container: ShapeID) -> [ShapeID] { seenAs[container] ?? [] }

    public func draw(over container: ShapeID?, in context: OverlayContext, opacity: CGFloat) {
        asked.append(Asked(container, opacity))
        let cg = context.cg
        cg.setStrokeColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        cg.setLineWidth(Self.width / context.zoom)
        cg.setAlpha(opacity)
        for line in lines where line.over == container {
            cg.addPath(line.merged.path)
            cg.strokePath()
        }
    }
}

/// Merges shapes as `merges` says.
public struct MergesPlugin: CanvasPlugin {
    private let merges: Merges
    public init(_ merges: Merges) { self.merges = merges }
    public var id: PluginID { "merges" }
    public func register(into registrar: inout PluginRegistrar) {
        registrar.mergesShapes { [merges] _ in merges.isOff ? nil : merges }
    }
}
