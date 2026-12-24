import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import TestKit

/// What the index's kinds were asked to do.
@MainActor final class IndexLog {
    var geometries: [ShapeID] = []
    var renders: [ShapeID] = []
    var hitTests: [ShapeID] = []
}

/// A shape painted just below its anchor that follows the containment of the shape it clings to, as a key does of its ends.
struct Cling: ShapeProps {
    static let kind: ShapeKind = "cling"
    static let properties = Properties<Cling> {
        Property("target", \.target)
    }
    var target: ShapeID?
}

struct ClingDefinition: ShapeDefinition, PaintOrderAnchored {
    func render(_ shape: ShapeRecord<Cling>, in context: RenderContext) {}
    func geometry(of shape: ShapeRecord<Cling>, in context: ShapeContext) -> ShapeGeometry {
        ShapeGeometry(outline: [], bounds: .zero, isClosed: false)
    }
    func paintAnchor(of shape: ShapeRecord<Cling>, in document: CanvasDocument) -> ShapeID? { shape.props.target }
    func paintsBelowAnchor(_ shape: ShapeRecord<Cling>, in document: CanvasDocument) -> Bool { true }
    func paintAnchorFollowsContainment(of shape: ShapeRecord<Cling>) -> [ShapeID] { shape.props.target.map { [$0] } ?? [] }
}

/// A line between two shapes that is painted behind every card, as a program's arrow may be (`paintsBehind`).
struct Strand: ShapeProps {
    static let kind: ShapeKind = "strand"
    static let properties = Properties<Strand> {
        Property("from", \.from)
        Property("to", \.to)
        Property("above", \.above)
    }
    var from: ShapeID?
    var to: ShapeID?
    /// Painted as any other instead, above `to`.
    var above = false
}

struct StrandDefinition: ShapeDefinition, PaintOrderAnchored {
    func render(_ shape: ShapeRecord<Strand>, in context: RenderContext) {}
    func geometry(of shape: ShapeRecord<Strand>, in context: ShapeContext) -> ShapeGeometry {
        ShapeGeometry(outline: [], bounds: .zero, isClosed: false)
    }
    func paintAnchor(of shape: ShapeRecord<Strand>, in document: CanvasDocument) -> ShapeID? { shape.props.to }
    func paintsBehind(_ shape: ShapeRecord<Strand>) -> [ShapeID]? { shape.props.above ? nil : [shape.props.from, shape.props.to].compactMap { $0 } }
}

/// A 10 × 10 square on its host's top-right corner (at the origin without one): its geometry looks
/// the host up, as a connector's looks up the shapes it joins.
struct Marker: ShapeProps {
    static let kind: ShapeKind = "marker"
    static let properties = Properties<Marker> {
        Property("host", \.host)
    }
    var host: ShapeID?
}

struct MarkerDefinition {
    let log: IndexLog
}

extension MarkerDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Marker>, in context: RenderContext) { log.renders.append(shape.id) }

    func geometry(of shape: ShapeRecord<Marker>, in context: ShapeContext) -> ShapeGeometry {
        log.geometries.append(shape.id)
        let host = shape.props.host.flatMap { context.geometry(of: $0)?.bounds }
        let corner = host.map { CGPoint(x: $0.maxX, y: $0.minY) } ?? .zero
        return ShapeGeometry(outline: CGRect(center: corner, size: CGSize(width: 10, height: 10)).polygon)
    }
}

/// A square at the origin, ten units a side for every shape on the board: its geometry reads the
/// whole document.
struct Census: ShapeProps {
    static let kind: ShapeKind = "census"
    static let properties = Properties<Census> {}
}

struct CensusDefinition {}

extension CensusDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Census>, in context: RenderContext) {}

    func geometry(of shape: ShapeRecord<Census>, in context: ShapeContext) -> ShapeGeometry {
        let side = CGFloat(context.document.shapes.count) * 10
        return ShapeGeometry(outline: CGRect(x: 0, y: 0, width: side, height: side).polygon)
    }
}

/// A square at the origin, 20 view points a side at any zoom: its geometry reads the camera.
struct Badge: ShapeProps {
    static let kind: ShapeKind = "badge"
    static let properties = Properties<Badge> {}
}

struct BadgeDefinition {}

extension BadgeDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Badge>, in context: RenderContext) {}

    func geometry(of shape: ShapeRecord<Badge>, in context: ShapeContext) -> ShapeGeometry {
        let side = 20 / context.zoom
        return ShapeGeometry(outline: CGRect(x: 0, y: 0, width: side, height: side).polygon)
    }
}

/// A segment, hit within 5 view points and 2 world units of it, as its hit margin says.
struct Wire: ShapeProps {
    static let kind: ShapeKind = "wire"
    static let properties = Properties<Wire> {
        Property("from", \.from).required()
        Property("to", \.to).required()
    }
    var from: CGPoint
    var to: CGPoint
}

extension Wire {
    init() { self.init(from: .zero, to: .zero) }
}

struct WireDefinition {
    let log: IndexLog
}

extension WireDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Wire>, in context: RenderContext) {}

    func geometry(of shape: ShapeRecord<Wire>, in context: ShapeContext) -> ShapeGeometry {
        ShapeGeometry(outline: [shape.props.from, shape.props.to], isClosed: false)
    }

    func hitTest(_ point: CGPoint, on shape: ShapeRecord<Wire>, in context: ShapeContext) -> Bool {
        log.hitTests.append(shape.id)
        return distanceToSegment(from: point, shape.props.from, shape.props.to) <= 5 / context.zoom + 2
    }

    var hitMargin: HitMargin { HitMargin(world: 2, view: 5) }
}

/// The key of the side a sizer is laid out with.
let sizerSide = LayoutInputKey<CGFloat>("sizer-side")

/// A square at the origin, 10 units a side unless a layout input says another: its geometry reads
/// something no record holds.
struct Sizer: ShapeProps {
    static let kind: ShapeKind = "sizer"
    static let properties = Properties<Sizer> {}
}

struct SizerDefinition {
    let log: IndexLog
}

extension SizerDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Sizer>, in context: RenderContext) {}

    func geometry(of shape: ShapeRecord<Sizer>, in context: ShapeContext) -> ShapeGeometry {
        log.geometries.append(shape.id)
        let side = context.layoutInput(sizerSide, for: shape.id) ?? 10
        return ShapeGeometry(outline: CGRect(x: 0, y: 0, width: side, height: side).polygon)
    }
}

struct IndexKinds: CanvasPlugin {
    let log: IndexLog
    var id: PluginID { "index-kinds" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(MarkerDefinition(log: log))
        registrar.shape(CensusDefinition())
        registrar.shape(BadgeDefinition())
        registrar.shape(WireDefinition(log: log))
        registrar.shape(SizerDefinition(log: log))
    }
}

// What the editor keeps from frame to frame (each shape's geometry and extent, the paint order)
// must always be what working it all out again would give.
@MainActor let shapeIndexTests = Suite("Shape index", [
    test("a geometry that looks up another shape follows it, and is worked out again only when that shape changes") {
        let log = IndexLog()
        let h = try EditorHarness(plugins: [FixturesPlugin(), IndexKinds(log: log)])
        let host = h.add(Box(CGRect(x: 0, y: 0, width: 100, height: 100)))
        let other = h.add(Box(CGRect(x: 0, y: 200, width: 100, height: 100)))
        let marker = h.add(Marker(host: host))
        expectEqual(h.editor.shape(at: CGPoint(x: 102, y: -2)), marker, "on the host's top-right corner")
        _ = h.editor.paintOrder(in: .infinite)
        let worked = log.geometries.count
        h.editor.transact { $0.update(other, as: Box.self) { $0.frame.origin.x = 50 } }
        _ = h.editor.paintOrder(in: .infinite)
        expectEqual(log.geometries.count, worked, "another shape changed: the marker's geometry is kept")
        h.editor.transact { $0.update(host, as: Box.self) { $0.frame.origin.x = 300 } }
        _ = h.editor.paintOrder(in: .infinite)
        expectEqual(log.geometries.count, worked + 1, "its host changed: worked out again")
        expectEqual(h.editor.shape(at: CGPoint(x: 102, y: -2)), nil)
        expectEqual(h.editor.shape(at: CGPoint(x: 402, y: -2)), marker, "it went with its host")
        expectEqual(h.editor.paintOrder(in: CGRect(x: 380, y: -20, width: 40, height: 40)).map(\.id), [host, marker])
        expectEqual(h.editor.paintOrder(in: CGRect(x: 80, y: -20, width: 40, height: 40)).map(\.id), [])
        h.editor.transact { $0.delete([host]) }
        expectEqual(h.editor.shape(at: CGPoint(x: 2, y: 2)), marker, "at the origin, its host gone")
    },
    test("a geometry that reads a layout input is worked out again when the input changes, and what looked it up with it, and nothing is stored") {
        let log = IndexLog()
        let h = try EditorHarness(plugins: [FixturesPlugin(), IndexKinds(log: log)])
        let sizer = h.add(Sizer())
        let other = h.add(Sizer())
        let marker = h.add(Marker(host: sizer))
        @MainActor func side(_ id: ShapeID) -> CGFloat? { h.editor.shapeContext.geometry(of: id)?.bounds.width }
        @MainActor func count(_ id: ShapeID) -> Int { log.geometries.filter { $0 == id }.count }
        expectEqual([side(sizer), side(other)], [10, 10])
        expectEqual(h.editor.shapeContext.geometry(of: marker)?.bounds.midX, 10, "the marker on the sizer's corner")
        let worked = (count(sizer), count(other), count(marker))
        let revision = h.editor.revision, undo = h.editor.undoHistory.undoName, document = h.editor.document
        h.editor.setLayoutInput(sizerSide, 30, for: sizer)
        expectEqual(side(sizer), 30)
        expectEqual(h.editor.shapeContext.geometry(of: marker)?.bounds.midX, 30, "the marker looked the sizer up: it followed")
        expectEqual([count(sizer), count(other), count(marker)], [worked.0 + 1, worked.1, worked.2 + 1], "the sizer and the marker that looks it up, not the other sizer")
        expectEqual(h.editor.document, document, "nothing stored")
        expectEqual(h.editor.revision, revision, "no commit")
        expectEqual(h.editor.undoHistory.undoName, undo, "no step")
        h.editor.setLayoutInput(sizerSide, 30, for: sizer)
        _ = side(sizer)
        expectEqual(count(sizer), worked.0 + 1, "the same input again costs nothing")
        h.editor.setLayoutInput(sizerSide, nil, for: sizer)
        expectEqual(side(sizer), 10, "taken back")
        h.editor.setLayoutInput(sizerSide, 50, for: other)
        h.editor.shapesDidChangeLayout([sizer, ShapeID()])
        expectEqual([side(sizer), side(other)], [10, 50], "each its own")
        let mark = h.editor.damageMark
        h.editor.setLayoutInput(sizerSide, 20, for: sizer)
        expect(h.editor.damage(since: mark).contains(CGRect(x: 0, y: 0, width: 20, height: 20)), "the minimap redraws where it grew")
    },
    test("a geometry that reads the whole document is worked out again after every change") {
        let h = try EditorHarness(plugins: [FixturesPlugin(), IndexKinds(log: IndexLog())])
        let census = h.add(Census())
        expectEqual(h.editor.shape(at: CGPoint(x: 15, y: 15)), nil, "one shape: 10 × 10")
        h.add(Box(CGRect(x: 500, y: 500, width: 10, height: 10)))
        expectEqual(h.editor.shape(at: CGPoint(x: 15, y: 15)), census, "two shapes: 20 × 20")
    },
    test("a geometry that reads the camera is worked out again when the camera changes") {
        let h = try EditorHarness(plugins: [FixturesPlugin(), IndexKinds(log: IndexLog())])
        let badge = h.add(Badge())
        expectEqual(h.editor.shape(at: CGPoint(x: 15, y: 15)), badge, "20 world units at 100%")
        h.editor.camera = Camera(origin: .zero, zoom: 2)
        expectEqual(h.editor.shape(at: CGPoint(x: 15, y: 15)), nil, "10 at 200%")
        h.editor.camera = Camera(origin: .zero, zoom: 0.5)
        expectEqual(h.editor.shape(at: CGPoint(x: 30, y: 30)), badge, "40 at 50%")
        expectEqual(h.editor.paintOrder(in: CGRect(x: 30, y: 30, width: 5, height: 5)).map(\.id), [badge])
    },
    test("a context made before a change keeps to its own document") {
        let h = try EditorHarness(plugins: [FixturesPlugin()])
        let box = h.add(Box(CGRect(x: 0, y: 0, width: 10, height: 10)))
        let before = h.editor.shapeContext
        _ = before.geometry(of: box)
        h.editor.transact { $0.update(box, as: Box.self) { $0.frame.origin.x = 100 } }
        expectEqual(before.geometry(of: box)?.bounds, CGRect(x: 0, y: 0, width: 10, height: 10))
        expect(before.hitTest(CGPoint(x: 5, y: 5), shape: box))
        expectEqual(h.editor.shapeContext.geometry(of: box)?.bounds, CGRect(x: 100, y: 0, width: 10, height: 10))
        expect(!h.editor.shapeContext.hitTest(CGPoint(x: 5, y: 5), shape: box))
    },
    test("hit testing asks a shape only about points within its bounds and the hit margin it declares") {
        let log = IndexLog()
        let h = try EditorHarness(plugins: [FixturesPlugin(), IndexKinds(log: log)])
        let wire = h.add(Wire(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 100, y: 0)))
        expectEqual(h.editor.shape(at: CGPoint(x: 50, y: 6.5)), wire, "within 5 pt and 2 world units")
        expectEqual(h.editor.shape(at: CGPoint(x: 50, y: 7.5)), nil)
        h.editor.camera = Camera(origin: .zero, zoom: 0.25)
        expectEqual(h.editor.shape(at: CGPoint(x: 50, y: 21.5)), wire, "5 pt is 20 world units at 25%")
        expect(h.editor.shapeContext.hitTest(CGPoint(x: 104, y: 21.5), shape: wire))
        log.hitTests = []
        expectEqual(h.editor.shape(at: CGPoint(x: 50, y: 500)), nil)
        expect(!h.editor.shapeContext.hitTest(CGPoint(x: 50, y: 500), shape: wire))
        expectEqual(log.hitTests, [], "nowhere near it, so never asked")
    },
    test("drawing culls a shape without a box by its geometry; one with no outline always draws") {
        let log = IndexLog()
        let h = try EditorHarness(plugins: [FixturesPlugin(), IndexKinds(log: log)])
        let host = h.add(Box(CGRect(x: 0, y: 0, width: 100, height: 100)))
        let marker = h.add(Marker(host: host))
        let loose = h.add(Tag(target: nil))
        _ = renderBitmap(h.editor, size: CGSize(width: 300, height: 300))
        expectEqual(log.renders, [marker])
        h.editor.transact { $0.update(host, as: Box.self) { $0.frame.origin = CGPoint(x: 5000, y: 5000) } }
        log.renders = []
        _ = renderBitmap(h.editor, size: CGSize(width: 300, height: 300))
        expectEqual(log.renders, [], "its host took it out of view")
        expectEqual(h.editor.paintOrder(in: CGRect(x: -900, y: -900, width: 1, height: 1)).map(\.id), [loose],
                    "a tag has no outline to cull it by")
    },
    test("the paint order holds through changes that don't move anything in it, and follows those that do") {
        let h = try EditorHarness(plugins: [FixturesPlugin()])
        let a = h.add(Box(CGRect(x: 0, y: 0, width: 100, height: 100)))
        let b = h.add(Box(CGRect(x: 200, y: 0, width: 100, height: 100)))
        let tag = h.add(Tag(target: a))
        expectEqual(h.editor.paintOrder().map(\.id), [a, tag, b])
        h.editor.transact { $0.update(a, as: Box.self) { $0.frame.origin.y = 50 } }
        expectEqual(h.editor.paintOrder().map(\.id), [a, tag, b])
        h.editor.transact { $0.update(tag, as: Tag.self) { $0.props.target = b } }
        expectEqual(h.editor.paintOrder().map(\.id), [a, b, tag], "above its new anchor")
        h.editor.transact { $0.bringToFront(a) }
        expectEqual(h.editor.paintOrder().map(\.id), [b, tag, a])
        h.editor.transact { $0.delete([b]) }
        expectEqual(h.editor.paintOrder().map(\.id), [a, tag], "on top, its anchor gone")
    },
    test("a shape's solid is its bounds where it has an inside, asked of the editor's context and of a plain one alike") {
        let h = try EditorHarness(plugins: [FixturesPlugin()])
        let box = h.add(Box(CGRect(x: 10, y: 20, width: 100, height: 50)))
        let disc = h.add(Disc(CGRect(x: -40, y: 0, width: 60, height: 30)))
        let plain = ShapeContext(document: h.editor.document, registry: h.editor.registry)
        for context in [h.editor.shapeContext, plain] {
            expectEqual(context.solidBounds(of: box), CGRect(x: 10, y: 20, width: 100, height: 50))
            expectEqual(context.solidBounds(of: disc), CGRect(x: -40, y: 0, width: 60, height: 30), "a round shape's too: its bounds")
        }
        h.editor.transact { $0.update(box, as: Box.self) { $0.frame.origin = CGPoint(x: 300, y: 300) } }
        expectEqual(h.editor.shapeContext.solidBounds(of: box), CGRect(x: 300, y: 300, width: 100, height: 50), "where it is now")
        expectEqual(plain.solidBounds(of: box), CGRect(x: 10, y: 20, width: 100, height: 50), "a context made before keeps to its document")
    },
    test("a shape with no inside has no solid: a link between boxes, a tag, a shape that isn't there") {
        let h = try EditorHarness(plugins: [FixturesPlugin(), LinksPlugin()])
        let a = h.add(Box(CGRect(x: 0, y: 0, width: 100, height: 100)))
        let b = h.add(Box(CGRect(x: 300, y: 200, width: 100, height: 100)))
        let link = h.add(Link(from: a, to: b)), dangling = h.add(Link(from: a, to: nil)), tag = h.add(Tag(target: a))
        let plain = ShapeContext(document: h.editor.document, registry: h.editor.registry)
        expect(h.editor.shapeContext.geometry(of: link)?.isClosed == false, "the link is a line between the boxes")
        expectEqual(h.editor.shapeContext.geometry(of: link)?.bounds, CGRect(x: 50, y: 50, width: 300, height: 200), "with a width and a height, so only being open rules it out")
        for context in [h.editor.shapeContext, plain] {
            expect(context.solidBounds(of: a) != nil && context.solidBounds(of: b) != nil, "the boxes it joins have one")
            expectEqual(context.solidBounds(of: link), nil)
            expectEqual(context.solidBounds(of: dangling), nil, "with an end free, it draws nothing")
            expectEqual(context.solidBounds(of: tag), nil)
            expectEqual(context.solidBounds(of: ShapeID()), nil)
        }
    },
    test("a box with no width or no height has no solid, nor has one whose bounds are null or not finite") {
        let registry = try Registry(plugins: [FixturesPlugin()])
        let frames: [(String, CGRect)] = [("no width", CGRect(x: 0, y: 0, width: 0, height: 10)), ("no height", CGRect(x: 0, y: 0, width: 10, height: 0)),
                                         ("nothing", CGRect(x: 5, y: 5, width: 0, height: 0)), ("null", .null),
                                         ("endless", CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 10)),
                                         ("nowhere", CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10))]
        let boxes = frames.map { AnyShapeRecord(ShapeRecord(Box($0.1))) }
        let solid = AnyShapeRecord(ShapeRecord(Box(CGRect(x: 1, y: 2, width: 3, height: 4))))
        let context = ShapeContext(document: CanvasDocument(shapes: boxes + [solid]), registry: registry)
        for (box, (name, _)) in zip(boxes, frames) { expectEqual(context.solidBounds(of: box.id), nil, name) }
        expectEqual(context.solidBounds(of: solid.id), CGRect(x: 1, y: 2, width: 3, height: 4), "the one beside them")
    },
    test("a shape kept aside has no solid, whether its kind isn't installed or it didn't load") {
        func uuid(_ n: Int) -> String { String(format: "00000000-0000-0000-0000-%012d", n) }
        let json = """
        { "format" : 1, "schema" : { "box" : 0 }, "shapes" : [
            { "id" : "\(uuid(1))", "index" : "a0", "kind" : "gadget", "props" : { "frame" : [[0, 0], [10, 10]] } },
            { "id" : "\(uuid(2))", "index" : "a1", "kind" : "box", "props" : { "frame" : "wide" } },
            { "id" : "\(uuid(3))", "index" : "a2", "kind" : "box", "props" : { "frame" : [[0, 0], [10, 10]] } } ] }
        """
        let registry = try Registry(plugins: [FixturesPlugin()])
        let document = try BoardCodec(registry: registry).decode(Data(json.utf8)).document
        let ids = document.shapes.map(\.id)
        expectEqual(document.shapes.map(\.isOpaque), [true, true, false], "the gadget and the box that didn't load are kept aside")
        let editor = CanvasEditor(registry: registry, document: document, scheduler: ManualScheduler())
        for context in [editor.shapeContext, ShapeContext(document: document, registry: registry)] {
            expectEqual(context.solidBounds(of: ids[0]), nil, "no such kind here")
            expectEqual(context.solidBounds(of: ids[1]), nil, "a box, but not one this app can read")
            expectEqual(context.solidBounds(of: ids[2]), CGRect(x: 0, y: 0, width: 10, height: 10), "the box that loaded")
        }
    },
    test("a container change builds the paint list again only where it reaches a shape an anchored one follows, or a container holding one (review R26)") {
        #if DEBUG
        let h = try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin(), Contributor(id: "clings") { $0.shape(ClingDefinition()) }])
        let outer = h.add(Corral(CGRect(x: 700, y: -50, width: 1300, height: 600)))
        let corral = h.add(Corral(CGRect(x: 800, y: 0, width: 400, height: 300)))
        let a = h.add(Box(CGRect(x: 20, y: 40, width: 100, height: 60)))
        let loose = h.add(Box(CGRect(x: 420, y: 40, width: 100, height: 60)))
        let cling = h.add(Cling(target: a))
        _ = h.editor.paintOrder()
        var built = h.editor.paintListsBuilt
        h.editor.transact { $0.setContainer(loose, to: corral) }
        _ = h.editor.paintOrder()
        expectEqual(h.editor.paintListsBuilt, built, "a shape nothing clings to")
        h.editor.transact { $0.setContainer(corral, to: outer) }
        _ = h.editor.paintOrder()
        expectEqual(h.editor.paintListsBuilt, built, "a container holding none that is clung to")
        h.editor.transact { $0.setContainer(a, to: corral) }
        _ = h.editor.paintOrder()
        expect(h.editor.paintListsBuilt > built, "the shape clung to joined a container: built again")
        built = h.editor.paintListsBuilt
        h.editor.transact { $0.setContainer(corral, to: nil) }
        _ = h.editor.paintOrder()
        expect(h.editor.paintListsBuilt > built, "a container holding it left another")
        // The anchored shape goes: nothing follows the shape, so its containment is nothing to the list.
        h.editor.transact { $0.delete([cling]) }
        _ = h.editor.paintOrder()
        built = h.editor.paintListsBuilt
        h.editor.transact { $0.setContainer(a, to: outer) }
        _ = h.editor.paintOrder()
        expectEqual(h.editor.paintListsBuilt, built, "no one clings to it now")
        #endif
    },
    test("the shapes painted below their anchor are listed from a list a commit dropped, brought up to date first; a board with none lists none at no cost (review U9-C5)") {
        let h = try EditorHarness(plugins: [FixturesPlugin(), Contributor(id: "clings") { $0.shape(ClingDefinition()) }])
        let a = h.add(Box(CGRect(x: 20, y: 40, width: 100, height: 60)))
        let view = CGRect(x: -100, y: -100, width: 1000, height: 1000)
        expect(h.editor.shapesPaintedBelowAnchor(in: view).isEmpty, "none on the board")
        let cling = h.add(Cling(target: a))
        // A reorder drops the list; the first answer after it is the new list's.
        let other = h.add(Box(CGRect(x: 200, y: 40, width: 100, height: 60)))
        h.editor.transact { $0.bringToFront(a) }
        _ = other
        expectEqual(h.editor.shapesPaintedBelowAnchor(in: view).map(\.id), [cling])
        let order = h.editor.paintOrder().map(\.id)
        expectEqual(order.firstIndex(of: cling), order.firstIndex(of: a).map { $0 - 1 }, "just below its anchor")
    },
    test("a shape painted behind the rest is under every card, wherever its ends are in the stack, and above the containers under its ends") {
        let h = try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin(), Contributor(id: "strands") { $0.shape(StrandDefinition()) }])
        @MainActor func box(_ x: CGFloat, in corral: ShapeID? = nil) -> ShapeID {
            let id = h.add(Box(CGRect(x: x + 10, y: 10, width: 50, height: 50)))
            if let corral { h.editor.transact { $0.setContainer(id, to: corral) } }
            return id
        }
        @MainActor func order() -> [ShapeID] { h.editor.paintOrder().map(\.id) }
        let a = box(0), b = box(100), c = box(200)
        let high = h.add(Strand(from: b, to: c))
        expectEqual(order(), [high, a, b, c], "under a card it joins nothing to, the lowest")
        let plain = h.add(Strand(from: a, to: b, above: true))
        expectEqual(order(), [high, a, b, plain, c], "one that doesn't ask is where its anchor is")
        h.editor.transact { $0.update(plain, as: Strand.self) { $0.props.above = false } }
        expectEqual(order(), [high, plain, a, b, c], "until it asks")

        // Over the corral of an end, whose fill would hide it, and under the first card over that.
        let corral = h.add(Corral(CGRect(x: 1_000, y: 0, width: 200, height: 100)))
        let held = box(1_000, in: corral), last = box(400)
        let into = h.add(Strand(from: a, to: held))
        expectEqual(order(), [high, plain, a, b, c, corral, into, held, last])
        expectEqual(Set(h.editor.shapesPaintedBelowAnchor(in: .infinite).map(\.id)), [high, plain, into], "listed with those under an anchor of their own")
        // Between two cards over a corral neither is in, which the line crosses: over the corral too, whatever card is lowest.
        let over = box(500), across = h.add(Strand(from: last, to: over))
        expectEqual(order(), [high, plain, a, b, c, corral, into, across, held, last, over])
        // Joined to nothing: over every corral.
        h.editor.transact { $0.update(across, as: Strand.self) { $0.props.from = nil; $0.props.to = nil } }
        expectEqual(order(), [high, plain, a, b, c, corral, into, across, held, last, over])
        h.editor.transact { $0.delete([across, over]) }
        // The end goes under every card: so does the line.
        h.editor.transact { $0.setContainer(held, to: nil); $0.sendToBack(held) }
        expectEqual(order(), [high, plain, into, held, a, b, c, corral, last])
        h.editor.transact { $0.bringToFront(held); $0.setContainer(held, to: corral) }
        // The lowest card goes: under the next one.
        h.editor.transact { $0.delete([a]) }
        expectEqual(order().filter { $0 != plain && $0 != into && $0 != held }, [high, b, c, corral, last])
    },
    test("shapes painted behind the rest are put into the paint list kept, as a build would put them; one with no card to be under waits above its corral, and the first card is over it") {
        #if DEBUG
        let h = try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin(), Contributor(id: "strands") { $0.shape(StrandDefinition()) }])
        @MainActor func order() -> [ShapeID] { h.editor.paintOrder().map(\.id) }
        let corral = h.add(Corral(CGRect(x: 0, y: 0, width: 400, height: 400)))
        let inner = h.add(Corral(CGRect(x: 10, y: 10, width: 200, height: 200)))
        h.editor.transact { $0.setContainer(inner, to: corral) }
        let first = h.add(Strand(from: inner, to: corral))
        expectEqual(order(), [corral, first, inner], "no card: just above the corral its end is in")
        let card = h.add(Box(CGRect(x: 20, y: 20, width: 50, height: 50)))
        h.editor.transact { $0.setContainer(card, to: inner) }
        expectEqual(order(), [corral, inner, first, card], "a card came: just under it")

        let cards = (0..<20).map { h.add(Box(CGRect(x: CGFloat($0) * 60, y: 500, width: 50, height: 50))) }
        _ = order()
        let built = h.editor.paintListsBuilt
        var added: [ShapeID] = []
        for index in 1..<cards.count { added.append(h.add(Strand(from: cards[index - 1], to: cards[index]))) }
        h.editor.transact("Two") { transaction in
            for end in [cards[3], card] {
                let strand = ShapeRecord(Strand(from: cards[0], to: end))
                transaction.insert(strand)
                added.append(strand.id)
            }
        }
        let kept = order()
        expectEqual(h.editor.paintListsBuilt, built, "spliced into the list kept")
        // The lowest card is `card`, over the corrals, so every one is just under it.
        expectEqual(kept.prefix(2), [corral, inner], "the corrals lowest")
        expectEqual(Set(kept.prefix(kept.firstIndex(of: card)!)), Set([corral, inner, first] + added), "every one under the lowest card")
        h.editor.undo()
        h.editor.redo()
        expectEqual(order(), kept, "the order a full build gives")
        expect(h.editor.paintListsBuilt > built, "which the undo did")
        #endif
    },
])
