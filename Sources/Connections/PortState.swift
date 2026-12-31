import AppKit
import Canvas
import Geometry
import Selection
import Topology

/// A port's dot: its shape and the side it's on, and for a dot at an end of a row (`partPorts`), the row (its side then
/// `.left` or `.right`; any side of a shape that is all its one row, an endpoint's card, whose every dot is the row's).
/// What `editor.hoveredButton` and `editor.pressedButton` are while the pointer's on one.
public struct PortDot: Hashable, Sendable {
    public let shape: ShapeID
    public let side: PortSide
    public let part: PartID?
    public init(shape: ShapeID, side: PortSide, part: PartID? = nil) {
        self.shape = shape
        self.side = side
        self.part = part
    }
}

/// A dot where it is: its center, and the point on the shape's edge (a side's middle, a row's end, an end of the line a shape
/// has of its own over its rows) it stands out from.
struct PlacedDot {
    let dot: PortDot
    let center: CGPoint
    let edge: CGPoint
}

/// Per editor: every kind's ports (the port table, `KindPorts.table(in:)`) and the channels' colors,
/// found once (the registry is frozen); the ports of each shape that stands for others, kept until
/// what it stands for changes (`ports(of:)`); the shape whose dots show; and the connection being
/// drawn from one, while it is.
@MainActor
final class PortState {
    private unowned let editor: CanvasEditor
    let connector: ConnectorContribution?
    let kinds: [ShapeKind: KindPorts]
    let colors: [ChannelID: NSColor]
    /// The kinds whose dots may show at rest.
    let restingKinds: Set<ShapeKind>
    /// The shape whose dots show: the one with ports the pointer is over, or last was, while it's
    /// still within reach of them.
    private(set) var host: ShapeID? {
        didSet { if host != oldValue { editor.setNeedsDisplay() } }
    }
    /// The row of the host whose dots show (`partPorts`): the one the pointer is on, kept while it is near its dots.
    private(set) var hostPart: PartID? {
        didSet { if hostPart != oldValue { editor.setNeedsDisplay() } }
    }
    private var connection: Connection?
    private weak var connecting: (any Session)?
    /// What each stand-in's ports were, at the revision of its edges they were worked out at. Let go
    /// of with the shape, wherever it was (`forgetStandingPorts`), and with the file.
    private var standingPorts: [ShapeID: (revision: Int, ports: KindPorts?)] = [:]
    /// The graph, and the kinds that stand in for others: nil with none (found once, on first use,
    /// when every service exists).
    private lazy var standIns: (graph: TopologyIndex, kinds: Set<ShapeKind>)? = {
        guard let graph = editor.topology, !graph.standInKinds.isEmpty else { return nil }
        return (graph, graph.standInKinds)
    }()

    init(editor: CanvasEditor) {
        self.editor = editor
        let registry = editor.registry
        connector = registry.connector
        kinds = KindPorts.table(in: registry)
        colors = Dictionary(registry.contributions(to: Channels.self).map { ($0.value.id, $0.value.color) }) { first, _ in first }
        restingKinds = Set(kinds.filter { $0.value.showsAtRest != nil }.keys)
    }

    // MARK: Where a connection ends

    /// Whether two shapes may be joined by a connection on no channel because one of them joins anything (`joinsAnything`; a
    /// stand-in of either, by what it stands for, and never one that stands for nothing now): both ends of a connection, and
    /// neither a connection itself, nor holding the other (`mayConnect`).
    func joinsPlainly(_ a: AnyShapeRecord, _ b: AnyShapeRecord) -> Bool {
        guard let connector, !a.isOpaque, !b.isOpaque, a.kind != connector.kind, b.kind != connector.kind,
              ports(of: a)?.joinsAnything == true || ports(of: b)?.joinsAnything == true,
              standingKinds(of: a) != nil, standingKinds(of: b) != nil else { return false }
        let shapes = editor.shapeContext
        return shapes.mayConnect(a.id, b.id) && connector.canConnect(a.id, shapes) && connector.canConnect(b.id, shapes)
    }

    /// Where `connection` ends let go at `point` of `shape`, and on what (`CanvasEditor.ending(of:at:point:)`). The channel first:
    /// a pair that shares one is on it, as ever, and only a pair that shares none, or a shape met where it is none of its rows, is
    /// joined plainly.
    func ending(of connection: Connection, at shape: AnyShapeRecord, point: CGPoint?) -> ConnectionEnding? {
        let shapes = editor.shapeContext
        guard !shape.isOpaque, shapes.mayConnect(shape.id, connection.shape) else { return nil }
        let isOwn = shape.id == connection.shape
        // Back on its own shape a connection from a row joins two rows or nothing: let go on the line the row came from, it's no arrow.
        func isPlain() -> Bool { !(isOwn && connection.part != nil) && editor.document[connection.shape].map { joinsPlainly($0, shape) } == true }
        if let entry = dropEntry(of: shape, on: connection.channels, as: .target) {
            let channel = entry.channel
            guard entry.onParts else { return ConnectionEnding(isAtPart: false, channel: channel) }
            // On no row of it (the line it has of its own, or it shows none), or back from its dots as a whole: it as a whole, on the
            // channel where it takes it so, else plain.
            if let point, shapes.row(of: shape, at: point) == nil || isOwn && connection.part == nil {
                if entry.isWhole, !(isOwn && connection.part != nil) { return ConnectionEnding(isAtPart: false, channel: channel) }
                if isPlain() { return ConnectionEnding(isAtPart: false, channel: nil) }
            }
            return ConnectionEnding(isAtPart: true, channel: channel)
        }
        guard isPlain() else { return nil }
        return ConnectionEnding(isAtPart: !isOwn && shapes.plainEndIsAtPart(of: shape, at: point), channel: nil)
    }

    /// The ports of `shape` a connection let go on it would be at in `role`, on the first of `channels` it takes there, as a whole or at a
    /// row of it; nil where it takes none. What the shapes a stand-in stands for take on their rows alone, it takes while it shows
    /// those rows (a reference expanded: `showsRowsStoodFor`); a pill shows none to let go on, and a key let go on it would end at no
    /// row, so there they are named instead (Connect, `canvas draw`, a typed key).
    func dropEntry(of shape: AnyShapeRecord, on channels: [ChannelID], as role: PortRole) -> KindPorts.Entry? {
        guard let ports = ports(of: shape) else { return nil }
        lazy var showsRows = !isStandIn(shape) || showsRowsStoodFor(shape, in: editor.shapeContext)
        for channel in channels {
            if let entry = ports.entry(on: channel), entry.role.allows(role), entry.isWhole || showsRows { return entry }
        }
        return nil
    }

    // MARK: The rows a stand-in shows

    /// Whether a shape is of a kind that stands for others (Topology's stand-ins: a reference).
    func isStandIn(_ shape: AnyShapeRecord) -> Bool { standIns?.kinds.contains(shape.kind) == true }

    /// Whether a stand-in shows rows of what it stands for now: its geometry lists them, where it draws them (a reference expanded).
    /// Asked of the shape as it is, never kept: it opens and closes with nothing it stands for changing.
    func showsRowsStoodFor(_ shape: AnyShapeRecord, in shapes: ShapeContext) -> Bool {
        isStandIn(shape) && shapes.geometry(of: shape.id)?.parts.shownFrames.isEmpty == false
    }

    /// What a row a stand-in shows is called, and how it's met, by the shape it stands for that has the row; nil for a row of none.
    func partName(_ part: PartID, stoodForBy shape: AnyShapeRecord) -> PartName? {
        guard let topology = standIns?.graph, isStandIn(shape) else { return nil }
        for id in topology.forwards(of: shape.id) {
            if let stood = editor.shape(inFile: id), let name = editor.registry.parts(of: stood)?.first(where: { $0.id == part }) { return name }
        }
        return nil
    }

    // MARK: A shape's ports

    /// The ports a shape has: its kind's, from the port table; for a shape that stands for others
    /// (Topology's stand-ins: a reference), what it stands for now decides, instance by instance, a
    /// deliberate departure from ports being per kind. With one kind of shape stood for, that
    /// kind's channels and roles, in its order, on the stand-in's own sides; with several, the
    /// channels every kind takes, in the first's order, with the roles all allow; with none (it
    /// stands for nothing: empty, pending, missing, private, unavailable), none, so no dots show
    /// and no connection ends there. Standing only for shapes that join anything, it does too. Kept for each stand-in until its revision in Topology changes
    /// (re-pointed, what it stands for made private or deleted, an answer provided for it), so
    /// asking costs a dictionary hit; working them out reads the kinds it stands for, each once
    /// (`topology.standingKinds(of:)`), however many shapes it stands for.
    func ports(of record: AnyShapeRecord) -> KindPorts? {
        guard let own = kinds[record.kind] else { return nil }
        guard let (topology, standingKinds) = standIns, standingKinds.contains(record.kind) else { return own }
        let revision = topology.revision(of: record.id)
        if let kept = standingPorts[record.id], kept.revision == revision { return kept.ports }
        let stood = topology.standingKinds(of: record.id)
        let ports = stood.isEmpty ? nil : own.standing(for: stood.map { kinds[$0] }, asRow: topology.directPart(of: record.id) != nil)
        standingPorts[record.id] = (revision, ports)
        return ports
    }

    /// A kind's ports, as the port table has them (no stand-in's).
    func kindPorts(_ kind: ShapeKind) -> KindPorts? { kinds[kind] }

    /// What a connection made by name (Connect) reads of a shape as an end, as a drag reads its ports:
    /// none for a shape that stands in for nothing, the kinds a stand-in stands for, and nil for a
    /// stand-in that stands for nothing now (empty, pending, missing, private), where no connection ends.
    /// Each kind once, the first shape's first.
    func standingKinds(of record: AnyShapeRecord) -> [ShapeKind]? {
        guard let (topology, standingKinds) = standIns, standingKinds.contains(record.kind) else { return [] }
        let kinds = topology.standingKinds(of: record.id)
        return kinds.isEmpty ? nil : kinds
    }

    /// Whether `connection`'s end in `role` may be at `shape`, as far as what a stand-in stands for
    /// goes (the static rule, the connector's, lets every channel end at one, since its kind has
    /// ports on all): for a stand-in, the connection's channel must be one it takes now in that
    /// role. True for any other shape, and for a connection on no channel, or one no plugin
    /// declares, which binds wherever the connector's rules let it.
    func allows(_ connection: AnyShapeRecord, as role: PortRole, at shape: AnyShapeRecord) -> Bool {
        guard isStandIn(shape), let channel = connection[ChannelProperty.self], editor.registry.declares(channel) else { return true }
        return dropEntry(of: shape, on: [channel], as: role) != nil
    }

    /// Whether ports show at all: there's a connector, the select tool is current, the board takes
    /// shapes (a connection draws as one, and a locked subboard's board takes none:
    /// `isBoardReadOnly`), and the view isn't zoomed out past where a shape's dots can be told from
    /// its neighbors'.
    var isShowing: Bool {
        connector != nil && editor.currentToolID == .select && !editor.isBoardReadOnly && editor.camera.zoom >= PortStyle.minZoom
    }

    /// Whether a shape shows dots: its kind has some, and the connector can start from it (asked of
    /// the editor's document); while a shape is edited, only that one, so a row's band and dots under a pointer left at rest
    /// don't stay on a table the keys went on from (UX walk paste 9).
    func hasDots(_ id: ShapeID) -> Bool {
        if let editing = editor.editingShapeID, editing != id { return false }
        guard let connector, let record = editor.document[id], !record.isOpaque,
              ports(of: record)?.hasDots == true else { return false }
        return connector.canConnect(id, editor.shapeContext)
    }

    /// Whether a shape's dots show now with no pointer near.
    func showsAtRest(_ id: ShapeID) -> Bool {
        guard let record = editor.document[id], restingKinds.contains(record.kind), hasDots(id) else { return false }
        return kinds[record.kind]?.showsAtRest?(id, editor) == true
    }

    /// A shape's dots, in the order of `PortSide.allCases`, with their centers in world units: just
    /// outside the middle of each side of its bounds, `PortStyle.offset` view points out; then, for `part` (a row shown,
    /// with dots on its rows), one just outside each end of it, left then right. A shape with dots on its rows has its own
    /// ones left and right where a line to it as a whole meets it (`ShapeGeometry.entries`: an API's server's
    /// ends), and none there while a row's show, whose place they'd take. Every dot of a shape that is all its one row is its row's.
    func dots(of id: ShapeID, part: PartID? = nil) -> [PlacedDot] {
        guard let record = editor.document[id], let ports = ports(of: record), let bounds = bounds(of: id),
              let geometry = editor.shapeContext.geometry(of: id) else { return [] }
        let out = PortStyle.offset / editor.camera.zoom, hasRows = ports.hasPartDots
        let own = hasRows ? wholeRow(of: record) : nil
        let part = part ?? (ports.joinsAtParts ? restingPart(of: geometry) : nil)
        var placed: [PlacedDot] = PortSide.allCases.compactMap { side in
            guard ports.dots[side] != nil else { return nil }
            var edge = middle(of: side, of: bounds)
            if hasRows, side == .left || side == .right {
                guard part == nil else { return nil }
                if let entry = geometry.entries.first(where: { $0.normal.x == (side == .left ? -1 : 1) }) { edge = entry.point }
            }
            return PlacedDot(dot: PortDot(shape: id, side: side, part: own), center: Self.out(from: edge, on: side, by: out), edge: edge)
        }
        if let part = part ?? own, hasRows, let frame = geometry.parts.frame(part), frame.isShown {
            for side in [PortSide.left, .right] where !ports.partDots.isEmpty || ports.dots[side] != nil {
                let edge = middle(of: side, of: frame.rect)
                placed.append(PlacedDot(dot: PortDot(shape: id, side: side, part: part), center: Self.out(from: edge, on: side, by: out), edge: edge))
            }
        }
        return placed
    }

    /// The part whose dots a shape that is joined at its parts shows with no pointer on any: its last.
    private func restingPart(of geometry: ShapeGeometry) -> PartID? { geometry.parts.shownFrames.last(where: \.isConnectable)?.id }

    /// The row a shape is all of (an endpoint taken out of its API); nil for any other.
    private func wholeRow(of record: AnyShapeRecord) -> PartID? {
        guard editor.registry.isAllItsOneRow(record.kind) else { return nil }
        return editor.shapeContext.geometry(of: record.id)?.parts.shownFrames.first?.id
    }

    /// The point `out` from `edge`, away from the shape on `side`.
    private static func out(from edge: CGPoint, on side: PortSide, by out: CGFloat) -> CGPoint {
        switch side {
        case .top: CGPoint(x: edge.x, y: edge.y - out)
        case .right: CGPoint(x: edge.x + out, y: edge.y)
        case .bottom: CGPoint(x: edge.x, y: edge.y + out)
        case .left: CGPoint(x: edge.x - out, y: edge.y)
        }
    }

    /// The row of `id` whose dots a view point is in reach of (`partPorts`): the shown row whose band across holds it, the
    /// band as wide as the shape and a dot's reach on each side; nil for a shape with no dots on its rows, or none there. A shape
    /// that is all its one row is that row wherever the point is.
    func part(of id: ShapeID, atViewPoint point: CGPoint) -> PartID? {
        guard let record = editor.document[id], ports(of: record)?.hasPartDots == true,
              let geometry = editor.shapeContext.geometry(of: id) else { return nil }
        let camera = editor.camera, world = camera.toWorld(point)
        let reach = (PortStyle.offset + PortStyle.hitRadius) / camera.zoom
        guard world.x >= geometry.bounds.minX - reach, world.x <= geometry.bounds.maxX + reach else { return nil }
        if let row = wholeRow(of: record) { return geometry.bounds.insetBy(dx: -reach, dy: -reach).contains(world) ? row : nil }
        // A part that is no end (a path prefix's header) has no dots.
        return geometry.parts.shownFrame(atY: world.y).flatMap { $0.isConnectable ? $0.id : nil }
    }

    private func bounds(of id: ShapeID) -> CGRect? {
        guard let bounds = editor.shapeContext.geometry(of: id)?.bounds, !bounds.isNull, !bounds.isInfinite else { return nil }
        return bounds
    }

    private func middle(of side: PortSide, of bounds: CGRect) -> CGPoint {
        switch side {
        case .top: CGPoint(x: bounds.midX, y: bounds.minY)
        case .right: CGPoint(x: bounds.maxX, y: bounds.midY)
        case .bottom: CGPoint(x: bounds.midX, y: bounds.maxY)
        case .left: CGPoint(x: bounds.minX, y: bounds.midY)
        }
    }

    /// A shape's dots that show, of those on `sides` (all, if nil): those no shape painted above it
    /// that the select tool would press covers at its center (an arrow leaving it there, a neighbor
    /// on top), and that cover no value drawn there (a part of a chip: the dot of a color a formula
    /// gave), so what shows is what a press there presses. A shape lying on a bigger one shows its
    /// dots over it. Each dot looks only at what's between the middle of its side and its center,
    /// where the shape itself is sure to be found, so it costs what's near the dot. A connection to a
    /// shape that is met level (a reference's pill) always leaves by the dot, so those of its own don't
    /// cover it, as those at a row, painted beneath the cards, don't cover the row's: the next is drawn from
    /// it. That is asked first: a pill many arrows run into has them all there, and reading what a record
    /// binds costs far less than hitting its line.
    func liveDots(of id: ShapeID, part: PartID? = nil, on wanted: Set<PortDot>? = nil) -> [PlacedDot] {
        let shapes = editor.shapeContext, isMetLevel = isMetLevel(id)
        // An arrow from a part leaves by its dot, painted beneath the card or not.
        let atParts = editor.document[id].flatMap(ports(of:))?.joinsAtParts == true
        return dots(of: id, part: part).filter { dot in
            guard wanted?.contains(dot.dot) ?? true else { return false }
            let near = CGRect(enclosing: [dot.edge, dot.center]).insetBy(dx: -1, dy: -1)
            let order = editor.paintOrder(in: near)                   // back to front
            if let position = order.firstIndex(where: { $0.id == id }),
               order[(position + 1)...].contains(where: { above in
                   !((isMetLevel || atParts) && above.boundShapes(in: shapes).contains(id)) && shapes.hitTest(dot.center, shape: above.id) && editor.isSelectable(above.id)
               }) { return false }
            return editor.drawnPart(at: dot.center) == nil
        }
    }

    /// Whether every connection to a shape is met level (`ShapeGeometry.isMetLevel`, a reference's pill), and so leaves by one of its dots.
    private func isMetLevel(_ id: ShapeID) -> Bool { editor.shapeContext.geometry(of: id)?.isMetLevel ?? false }

    /// The dot under a view point, for the select tool (`CanvasButtons`): the nearest that shows
    /// within `PortStyle.hitRadius` of it, of the shape whose dots show, the shape under the point,
    /// or any shape with a dot there (a dot the pointer comes to straight from empty canvas shows its
    /// shape's, as data-canvas's halo does); but where the point is on a container (the core's: a
    /// frame's edge, or its tab), only on the dot's disc (`PortStyle.litRadius`), so the edge moves
    /// and resizes its frame right up to its own dots and those of what it holds, and the same where
    /// it is on a value drawn for a shape (`drawnPart(at:)`), which is rested on and opened, or on a connection
    /// that leaves by the dot (a reference's pill's), so one to a card close by can still be pressed, or on the box of a shape
    /// the dot isn't of, and there not at all where that box is so small on screen that the disc could cover its middle: a card with
    /// another right under it is moved by its middle at any zoom. Asked as the
    /// pointer moves, it also settles whose dots show: the dot's shape, or the shape of the nearest
    /// within reach that a press there doesn't take (the dots stay as the pointer crosses an edge to
    /// one); else the shape under the pointer, if it has ports; else the one that showed them, while the
    /// pointer is within reach of them (`isNear`: over empty canvas, or a shape without ports); else none.
    /// Of a kind's own handle (a selected arrow's end) and a dot, the nearer to the point is the one found, the handle where they are as near.
    func dot(atViewPoint point: CGPoint) -> PortDot? {
        // Nothing where the select tool hasn't seen the pointer move (just after a tool change, or a
        // first click into the window): no dots show there, so a press there presses what's under it.
        guard isShowing, editor.pointerOverCanvas != nil else {
            host = nil
            hostPart = nil
            return nil
        }
        let camera = editor.camera, world = camera.toWorld(point)
        let under = editor.selectableShape(at: world)
        let underHasDots = under.map(hasDots) ?? false
        var shapes: [ShapeID] = []
        if let host, isNear(host, point), hasDots(host) { shapes.append(host) }
        if let under, !shapes.contains(under), underHasDots { shapes.append(under) }
        let reach = (PortStyle.offset + PortStyle.hitRadius) / camera.zoom
        for record in editor.paintOrder(in: CGRect(x: world.x - reach, y: world.y - reach, width: reach * 2, height: reach * 2)).reversed()
        where !shapes.contains(record.id) && hasDots(record.id) {
            shapes.append(record.id)
        }
        // Each shape's row the point is on (a shape with dots on its rows), else the host's row while the point is near it.
        var rows: [ShapeID: PartID] = [:]
        for id in shapes {
            if let row = part(of: id, atViewPoint: point) {
                rows[id] = row
            } else if id == host, let row = hostPart,
                      dots(of: id, part: row).contains(where: { $0.dot.part != nil && camera.toView($0.center).distance(to: point) <= PortStyle.hitRadius }) {
                rows[id] = row
            }
        }
        let underRecord = under.flatMap { editor.document[$0] }, onContainer = underRecord.map(editor.registry.isContainer) ?? false
        /// On the box of a shape the dot isn't of: a card with another right under it, whose dot reaches over half of it.
        func onAnother(_ dot: PortDot) -> Bool { underRecord.map { $0.box != nil && $0.id != dot.shape } ?? false }
        // One a dot's disc could cover the middle of is all its own, or it couldn't be moved by that.
        let isSmall = !onContainer && underRecord.flatMap { editor.shapeContext.frame(of: $0) }
            .map { min($0.width, $0.height) * camera.zoom < 2 * (PortStyle.offset + PortStyle.litRadius) } ?? false
        let near: [(dot: PortDot, distance: CGFloat)] = shapes.flatMap { dots(of: $0, part: rows[$0]) }
            .filter { !(isSmall && onAnother($0.dot)) }
            .map { (dot: $0.dot, distance: camera.toView($0.center).distance(to: point)) }
            .filter { $0.distance <= PortStyle.hitRadius }
            .sorted { $0.distance < $1.distance }
        // Whether a dot shows is worked out only for the few this near.
        let nearest = near.first { !liveDots(of: $0.dot.shape, part: $0.dot.part, on: [$0.dot]).isEmpty }
        let onOwnLine = nearest.map { near in
            isMetLevel(near.dot.shape) && underRecord?.boundShapes(in: editor.shapeContext).contains(near.dot.shape) == true
        } ?? false
        let hit = nearest.flatMap { near in
            near.distance <= PortStyle.litRadius || (!onContainer && !onAnother(near.dot) && !onOwnLine && editor.drawnPart(at: world) == nil) ? near.dot : nil
        }
        // Of a kind's own handle (a selected arrow's end) and a dot, the nearer to the pointer is the one found, the handle where
        // they are as near: no shape is hovered there, so the press, the drag and the cursor are the handle's. A resize handle
        // leaves the dots be: its sides run their whole length, and the pointer crosses one on its way out to a dot. The dots that
        // showed stay, unlit, as the pointer crosses the handle, so the one it is heading for doesn't go; a handle alone starts none.
        let dotDistance: CGFloat? = hit == nil ? nil : nearest?.distance
        if let found = editor.handleHit(atViewPoint: point), !(found.handle.base is ResizeHandle), found.distance <= dotDistance ?? .infinity {
            if let host, !(isNear(host, point) && hasDots(host)) { self.host = nil }
            if host == nil { hostPart = nil }
            return nil
        }
        if let hit {
            host = hit.shape
        } else if let nearest {
            host = nearest.dot.shape
        } else if let under, underHasDots {
            host = under
        } else if let host, !(isNear(host, point) && hasDots(host)) {
            self.host = nil
        }
        hostPart = host.flatMap { rows[$0] }
        return hit
    }

    /// Whether a view point is within reach of a shape's dots: its bounds, grown by a dot's reach;
    /// but farther inside them than that only where the shape is under the point, so a hollow one's
    /// (a frame holding shapes, whose inside is the canvas and hovers nothing) show near its edge and
    /// go as the pointer goes in among what it holds.
    func isNear(_ id: ShapeID, _ point: CGPoint) -> Bool {
        guard let bounds = editor.shapeContext.geometry(of: id)?.bounds, !bounds.isNull, !bounds.isInfinite else { return false }
        let reach = PortStyle.offset + PortStyle.hitRadius, view = editor.camera.toView(bounds)
        guard view.insetBy(dx: -reach, dy: -reach).contains(point) else { return false }
        return !view.insetBy(dx: reach, dy: reach).contains(point) || editor.shapeContext.hitTest(editor.camera.toWorld(point), shape: id)
    }

    /// A drag from a dot, past the drag threshold: the connector's session drawing the connection,
    /// from where the dot was pressed (world units).
    func connect(from dot: PortDot, at origin: CGPoint) -> (any Session)? {
        guard let connector, let record = editor.document[dot.shape], let ports = ports(of: record),
              let channels = dot.part == nil ? ports.dots[dot.side] : ports.partDots, !channels.isEmpty || ports.joinsAnything else { return nil }
        let connection = Connection(shape: dot.shape, side: dot.side, part: dot.part, channels: channels, origin: origin)
        guard let session = connector.begin(connection, editor) else { return nil }
        self.connection = connection
        connecting = session
        // Its dots go with the drag; the release (or the next move) finds whose show then.
        host = nil
        hostPart = nil
        return session
    }

    /// The connection being drawn from a port, while its session runs.
    var activeConnection: Connection? {
        guard let connecting, editor.session === connecting else { return nil }
        return connection
    }

    /// Whether a shape's dots stay where a connection already leaves: each is another drag of what's there (an answer, dragged out again).
    func keepsTakenDots(_ id: ShapeID) -> Bool { editor.document[id].flatMap(ports(of:))?.joinsAtParts == true }

    /// The color of a dot: its first channel's, and gray for a plain one, which is on none.
    func color(of dot: PortDot) -> NSColor {
        guard let record = editor.document[dot.shape], let ports = ports(of: record),
              let channel = (dot.part == nil ? ports.dots[dot.side] : ports.partDots)?.first else { return PortStyle.plain }
        return colors[channel] ?? PortStyle.plain
    }
}

extension PortState: EditorService {
    func toolDidChange(from old: ToolID, to new: ToolID, in editor: CanvasEditor) {
        host = nil
        hostPart = nil
    }

    /// Editing ended (and went elsewhere, a shape placed beside by keys): the row whose dots and band showed under a pointer
    /// left at rest isn't where the person is any more; the next move finds whose show.
    func editingDidEnd(_ id: ShapeID, in editor: CanvasEditor) {
        host = nil
        hostPart = nil
    }

    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        if let host, changes.removed.contains(host) {
            self.host = nil
            hostPart = nil
        }
        forgetStandingPorts(changes)
    }

    /// Another board is shown: the shape whose dots showed, and any connection, were the board
    /// left's. Keeps nothing per board, so the switch's change set is never worked out; but a file
    /// put in place has none of the stand-ins kept (a shape of the same id may be one for others now).
    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        host = nil
        hostPart = nil
        connection = nil
        if change.isFileReplaced { standingPorts.removeAll() }
    }

    /// A stand-in's kept ports go with it: those a commit removed on the board shown, and those on a
    /// board it took or changed (`elsewhere`: one that only changed is worked out again when it's
    /// next asked, which is one miss), all of them for a board put in place. Nothing when none is
    /// kept, and a drag names no shape removed or on another board; otherwise a hit for each of the
    /// fewer of what's kept and what the commit names.
    private func forgetStandingPorts(_ changes: ChangeSet) {
        guard !standingPorts.isEmpty else { return }
        guard !changes.replacedDocument else { return standingPorts.removeAll() }
        for id in changes.removed { standingPorts[id] = nil }
        guard !changes.elsewhere.isEmpty else { return }
        if standingPorts.count < changes.elsewhere.count {
            for id in Array(standingPorts.keys) where changes.elsewhere.contains(id) { standingPorts[id] = nil }
        } else {
            for id in changes.elsewhere { standingPorts[id] = nil }
        }
    }

    #if DEBUG
    /// How many stand-ins' ports are kept (debug builds): what tests hold the upkeep to.
    var standingPortsKept: Int { standingPorts.count }
    #endif
}
