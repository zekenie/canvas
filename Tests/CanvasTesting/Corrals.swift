import AppKit
@_spi(Host) import Canvas

/// A box that holds shapes on its board (`ShapeContaining`), as a frame does: what core and
/// horizontal tests put shapes in containers with, so they never depend on Frames. It's hit anywhere
/// inside, by the default hit test.
public struct Corral: BoxShapeProps {
    public static let kind: ShapeKind = "corral"
    public static let properties = Properties<Corral> {
        Property("frame", \.frame).required()
    }
    public var frame: CGRect
    public init(_ frame: CGRect) { self.frame = frame }
}

extension Corral {
    public init() { self.init(.zero) }
}

struct CorralDefinition {}

extension CorralDefinition: ShapeDefinition {
    /// A pale fill with a gray edge.
    func render(_ shape: ShapeRecord<Corral>, in context: RenderContext) {
        context.cg.setFillColor(NSColor(white: 0.9, alpha: 1).cgColor)
        context.cg.fill(shape.frame)
        context.cg.setStrokeColor(NSColor.systemGray.cgColor)
        context.cg.setLineWidth(1 / context.zoom)
        context.cg.stroke(shape.frame)
    }
}

extension CorralDefinition: ShapeContaining {}

/// The "corral" kind, no tool. Apart from `FixturesPlugin`, so the registry reports tests pin don't
/// change.
public struct CorralsPlugin: CanvasPlugin {
    public init() {}
    public var id: PluginID { "corrals" }
    public func register(into registrar: inout PluginRegistrar) {
        registrar.shape(CorralDefinition())
    }
}

/// A box that holds shapes, hit as a frame is: while it holds any, only on its edge, `edgeReach`
/// view points either side (its inside is the canvas); while it holds none, anywhere inside too.
public struct Paddock: BoxShapeProps {
    public static let kind: ShapeKind = "paddock"
    public static let properties = Properties<Paddock> {
        Property("frame", \.frame).required()
    }
    /// How far either side of its edge it's pressed, in view points: a frame's.
    public static let edgeReach: CGFloat = 6
    public var frame: CGRect
    public init(_ frame: CGRect) { self.frame = frame }
}

extension Paddock {
    public init() { self.init(.zero) }
}

struct PaddockDefinition {}

extension PaddockDefinition: ShapeDefinition {
    /// A pale fill with a gray edge, as a corral's.
    func render(_ shape: ShapeRecord<Paddock>, in context: RenderContext) {
        context.cg.setFillColor(NSColor(white: 0.9, alpha: 1).cgColor)
        context.cg.fill(shape.frame)
        context.cg.setStrokeColor(NSColor.systemGray.cgColor)
        context.cg.setLineWidth(1 / context.zoom)
        context.cg.stroke(shape.frame)
    }

    func hitTest(_ point: CGPoint, on shape: ShapeRecord<Paddock>, in context: ShapeContext) -> Bool {
        let box = shape.frame, reach = Paddock.edgeReach / context.zoom
        guard box.insetBy(dx: -reach, dy: -reach).contains(point) else { return false }
        guard context.hasContents(shape.id) else { return true }
        let inside = box.insetBy(dx: reach, dy: reach)
        return inside.isEmpty || !inside.contains(point)
    }

    var hitMargin: HitMargin { HitMargin(view: Paddock.edgeReach) }
}

extension PaddockDefinition: ShapeContaining {}

/// The "paddock" kind, no tool: a container hollow as a frame is. Apart from `FixturesPlugin`, so
/// the registry reports tests pin don't change.
public struct PaddocksPlugin: CanvasPlugin {
    public init() {}
    public var id: PluginID { "paddocks" }
    public func register(into registrar: inout PluginRegistrar) {
        registrar.shape(PaddockDefinition())
    }
}

/// A box that holds shapes and keeps them out of a strip `foot` high along its foot (`ShapeContaining.contentInsets`).
public struct Tray: BoxShapeProps {
    public static let kind: ShapeKind = "tray"
    public static let properties = Properties<Tray> { Property("frame", \.frame).required() }
    public static let foot: CGFloat = 40
    public var frame: CGRect
    public init(_ frame: CGRect) { self.frame = frame }
}

extension Tray {
    public init() { self.init(.zero) }
}

struct TrayDefinition {}

extension TrayDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Tray>, in context: RenderContext) {}
}

extension TrayDefinition: ShapeContaining {
    var contentInsets: ContentInsets { ContentInsets(bottom: Tray.foot) }
}

/// The "tray" kind, no tool. Apart from `FixturesPlugin`, so the registry reports tests pin don't change.
public struct TraysPlugin: CanvasPlugin {
    public init() {}
    public var id: PluginID { "trays" }
    public func register(into registrar: inout PluginRegistrar) {
        registrar.shape(TrayDefinition())
    }
}

/// A box that holds shapes and in which nothing put down lies on what's there (`ShapeContaining.contentSpacing`).
public struct Rack: BoxShapeProps {
    public static let kind: ShapeKind = "rack"
    public static let properties = Properties<Rack> { Property("frame", \.frame).required() }
    public var frame: CGRect
    public init(_ frame: CGRect) { self.frame = frame }
}

extension Rack {
    public init() { self.init(.zero) }
}

struct RackDefinition {}

extension RackDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Rack>, in context: RenderContext) {}
}

extension RackDefinition: ShapeContaining {
    var contentSpacing: ContentSpacing? { ContentSpacing(beside: 20, below: 30, over: 10, edges: ContentInsets(top: 10, left: 10, bottom: 10, right: 10)) }
}

/// The "rack" kind, no tool.
public struct RacksPlugin: CanvasPlugin {
    public init() {}
    public var id: PluginID { "racks" }
    public func register(into registrar: inout PluginRegistrar) {
        registrar.shape(RackDefinition())
    }
}

extension CanvasEditor {
    /// Puts each shape of `ids` in `container` (nil: on the board directly), in one transaction.
    public func put(_ ids: [ShapeID], in container: ShapeID?) {
        transact { transaction in
            for id in ids { transaction.setContainer(id, to: container) }
        }
    }

    /// The container a shape is in, as the core goes by it; nil on the board directly.
    public func holder(of id: ShapeID) -> ShapeID? {
        document.container(of: id, containingKinds: registry.containingKinds)
    }
}

/// A box that keeps what it holds in a line (`ShapeContaining.contentLine`), over a strip `foot` high along its foot.
public struct Ladder: BoxShapeProps {
    public static let kind: ShapeKind = "ladder"
    public static let properties = Properties<Ladder> { Property("frame", \.frame).required() }
    public static let foot: CGFloat = 20
    public static let line = ContentLine(gap: 10, edges: ContentInsets(top: 30, left: 20, bottom: 10, right: 20), width: 100, leastHeight: 40)
    /// As big as it is with nothing in it.
    public static let empty = CGSize(width: 140, height: 100)
    public var frame: CGRect
    public init(_ frame: CGRect) { self.frame = frame }
}

extension Ladder {
    public init() { self.init(.zero) }
    /// An empty one with its top left corner there.
    public init(at origin: CGPoint) { self.init(CGRect(origin: origin, size: Self.empty)) }
}

struct LadderDefinition {}

extension LadderDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Ladder>, in context: RenderContext) {
        context.cg.setFillColor(NSColor(white: 0.9, alpha: 1).cgColor)
        context.cg.fill(shape.frame)
    }
}

extension LadderDefinition: ShapeContaining {
    var takesInWhatItLandsOn: Bool { false }
    var contentInsets: ContentInsets { ContentInsets(bottom: Ladder.foot) }
    var contentLine: ContentLine? { Ladder.line }
}

/// A box that is as wide as the line and `height` tall in a line (`FitsLines`), but one `isKept` the size it is.
public struct Rung: BoxShapeProps {
    public static let kind: ShapeKind = "rung"
    public static let properties = Properties<Rung> {
        Property("frame", \.frame).required()
        Property("isKept", \.isKept)
    }
    public static let height: CGFloat = 20
    public var frame: CGRect
    public var isKept: Bool
    public init(_ frame: CGRect, isKept: Bool = false) {
        self.frame = frame
        self.isKept = isKept
    }
}

extension Rung {
    public init() { self.init(.zero) }
}

struct RungDefinition {}

extension RungDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Rung>, in context: RenderContext) {
        context.cg.setFillColor(NSColor(white: 0.6, alpha: 1).cgColor)
        context.cg.fill(shape.frame)
    }
}

extension RungDefinition: FitsLines {
    func fit(_ shape: inout ShapeRecord<Rung>, to line: ContentLine) {
        if !shape.props.isKept { shape.props.frame.size = CGSize(width: line.width, height: Rung.height) }
    }
}

/// The "ladder" and "rung" kinds, no tool. Apart from `FixturesPlugin`, so the registry reports tests pin don't change.
public struct LaddersPlugin: CanvasPlugin {
    public init() {}
    public var id: PluginID { "ladders" }
    public func register(into registrar: inout PluginRegistrar) {
        registrar.shape(LadderDefinition())
        registrar.shape(RungDefinition())
    }
}
