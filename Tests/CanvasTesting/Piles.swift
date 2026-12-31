import AppKit
@_spi(Host) import Canvas

// A shape that makes room below it as it grows (`MakesRoomAsItGrows`): what the core's tests of the push draw with, so
// they never depend on the engineering kit. A pile is laid out as tall as its layers, as a table is as tall as its rows,
// and a value a plugin sets for it (`Piles.waiting`) lays it out a layer taller, as an editing view's waiting line does.

/// A box laid out `Pile.layer` tall a layer, its width as stored.
public struct Pile: BoxShapeProps {
    public static let kind: ShapeKind = "pile"
    public static let properties = Properties<Pile> {
        Property("frame", \.frame).required()
        Property("layers", \.layers)
    }
    /// How tall a layer is, in world units.
    public static let layer: CGFloat = 20
    public var frame: CGRect
    public var layers: Int
    public init(_ frame: CGRect, layers: Int = 1) {
        self.frame = frame
        self.layers = layers
    }
}

extension Pile {
    public init() { self.init(.zero) }
}

/// A pile that keeps room below it as it grows (`MakesRoomAsItGrows.roomKeptBelow`): `Keeper.kept` world units.
public struct Keeper: BoxShapeProps {
    public static let kind: ShapeKind = "keeper"
    public static let properties = Properties<Keeper> {
        Property("frame", \.frame).required()
        Property("layers", \.layers)
    }
    /// The room it keeps clear below its bottom, world units.
    public static let kept: CGFloat = 30
    /// The room it keeps clear beside its right edge, world units.
    public static let keptBeside: CGFloat = 50
    public var frame: CGRect
    public var layers: Int
    public init(_ frame: CGRect, layers: Int = 1) {
        self.frame = frame
        self.layers = layers
    }
}

extension Keeper {
    public init() { self.init(.zero) }
}

struct KeeperDefinition {}

extension KeeperDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Keeper>, in context: RenderContext) {
        context.cg.setFillColor(NSColor.systemOrange.cgColor)
        context.cg.fill(context.shapes.frame(of: shape))
    }
}

extension KeeperDefinition: LaidOutBox {
    func laidOutSize(of shape: ShapeRecord<Keeper>, in context: ShapeContext) -> CGSize {
        CGSize(width: shape.frame.width, height: Pile.layer * CGFloat(max(shape.props.layers, 1)))
    }
}

extension KeeperDefinition: MakesRoomAsItGrows {
    var roomKeptBelow: CGFloat { Keeper.kept }
    var roomKeptBeside: CGFloat { Keeper.keptBeside }
}

/// A pile that makes room only when an agent writes it (`MakesRoomWhenWritten`), as a note does.
public struct Slate: BoxShapeProps {
    public static let kind: ShapeKind = "slate"
    public static let properties = Properties<Slate> {
        Property("frame", \.frame).required()
        Property("layers", \.layers)
    }
    public var frame: CGRect
    public var layers: Int
    public init(_ frame: CGRect, layers: Int = 1) {
        self.frame = frame
        self.layers = layers
    }
}

extension Slate {
    public init() { self.init(.zero) }
}

struct SlateDefinition {}

extension SlateDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Slate>, in context: RenderContext) {
        context.cg.setFillColor(NSColor.systemGray.cgColor)
        context.cg.fill(context.shapes.frame(of: shape))
    }
}

extension SlateDefinition: LaidOutBox {
    func laidOutSize(of shape: ShapeRecord<Slate>, in context: ShapeContext) -> CGSize {
        CGSize(width: shape.frame.width, height: Pile.layer * CGFloat(max(shape.props.layers, 1)))
    }
}

extension SlateDefinition: MakesRoomWhenWritten {}

/// A pile that opens in place, as a file's card does (`MakesRoomAsItGrows.opened(_:)`): each of its folds that's open is as many layers
/// more as it says.
public struct Drawer: BoxShapeProps {
    public static let kind: ShapeKind = "drawer"
    public static let properties = Properties<Drawer> {
        Property("frame", \.frame).required()
        Property("layers", \.layers)
        Property("open", \.open)
    }
    public var frame: CGRect
    public var layers: Int
    /// How many layers each fold that's open shows.
    public var open: [Int]
    public init(_ frame: CGRect, layers: Int = 1, open: [Int] = []) {
        self.frame = frame
        self.layers = layers
        self.open = open
    }
}

extension Drawer {
    public init() { self.init(.zero) }
}

struct DrawerDefinition {}

extension DrawerDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Drawer>, in context: RenderContext) {
        context.cg.setFillColor(NSColor.systemTeal.cgColor)
        context.cg.fill(context.shapes.frame(of: shape))
    }
}

extension DrawerDefinition: LaidOutBox {
    func laidOutSize(of shape: ShapeRecord<Drawer>, in context: ShapeContext) -> CGSize {
        CGSize(width: shape.frame.width, height: Pile.layer * CGFloat(max(shape.props.layers, 1) + shape.props.open.reduce(0, +)))
    }
}

extension DrawerDefinition: MakesRoomAsItGrows {
    func opened(_ shape: ShapeRecord<Drawer>) -> Set<String> { Set(shape.props.open.map(String.init)) }
}

public enum Piles {
    /// A layer shown while a pile is handled, never written: what the push never counts.
    public static let waiting = LayoutInputKey<Bool>("pile-waiting")
}

struct PileDefinition {}

extension PileDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Pile>, in context: RenderContext) {
        context.cg.setFillColor(NSColor.systemBrown.cgColor)
        context.cg.fill(context.shapes.frame(of: shape))
    }
}

extension PileDefinition: LaidOutBox {
    func laidOutSize(of shape: ShapeRecord<Pile>, in context: ShapeContext) -> CGSize {
        let layers = max(shape.props.layers, 1) + (context.layoutInput(Piles.waiting, of: shape) == true ? 1 : 0)
        return CGSize(width: shape.frame.width, height: Pile.layer * CGFloat(layers))
    }
}

extension PileDefinition: MakesRoomAsItGrows {}

extension CanvasEditor {
    /// Sets how many layers a pile has, in one step called "Add Layer".
    public func setLayers(_ layers: Int, of id: ShapeID) {
        transact("Add Layer") { $0.update(id, as: Pile.self) { $0.props.layers = layers } }
    }

    /// The same for a `Slate`, written by an agent or, with `byAgent` false, as a person would.
    public func setSlateLayers(_ layers: Int, of id: ShapeID, byAgent: Bool) {
        transact("Add Layer") {
            $0.byAgent = byAgent
            $0.update(id, as: Slate.self) { $0.props.layers = layers }
        }
    }

    /// The same for a `Keeper`.
    public func setKeeperLayers(_ layers: Int, of id: ShapeID) {
        transact("Add Layer") { $0.update(id, as: Keeper.self) { $0.props.layers = layers } }
    }

    /// Opens the fold of a `Drawer` that is `fold` layers more, or closes it where it's open, in one step called "Open Fold" or "Close Fold".
    public func turn(_ fold: Int, of id: ShapeID) {
        let isOpen = document[id]?.typed(as: Drawer.self)?.props.open.contains(fold) == true
        transact(isOpen ? "Close Fold" : "Open Fold") {
            $0.update(id, as: Drawer.self) { if isOpen { $0.props.open.removeAll { $0 == fold } } else { $0.props.open.append(fold) } }
        }
    }

    /// Sets how many layers a `Drawer` has besides its folds, as typing in it does.
    public func setDrawerLayers(_ layers: Int, of id: ShapeID) {
        transact("Add Layer") { $0.update(id, as: Drawer.self) { $0.props.layers = layers } }
    }

    /// Makes a pile `width` wide, in one step called "Widen": as its words need (`widenedByWords`), as a line typed does, or by
    /// hand, as a handle drags it, which makes room for nothing.
    public func setWidth(_ width: CGFloat, of id: ShapeID, byWords: Bool = true) {
        transact("Widen") {
            if byWords { $0.widenedByWords(id) }
            $0.update(id, as: Pile.self) { $0.props.frame.size.width = width }
        }
    }

    /// The same for a `Keeper`, which keeps room beside it.
    public func setKeeperWidth(_ width: CGFloat, of id: ShapeID) {
        transact("Widen") {
            $0.widenedByWords(id)
            $0.update(id, as: Keeper.self) { $0.props.frame.size.width = width }
        }
    }
}

/// The "pile" kind, no tool. Apart from `FixturesPlugin`, as `CorralsPlugin` is, so the registry reports tests pin don't
/// change.
public struct PilesPlugin: CanvasPlugin {
    public init() {}
    public var id: PluginID { "piles" }
    public func register(into registrar: inout PluginRegistrar) {
        registrar.shape(PileDefinition())
        registrar.shape(KeeperDefinition())
        registrar.shape(SlateDefinition())
        registrar.shape(DrawerDefinition())
    }
}
