import Canvas
import CoreGraphics

/// The part of a shape the pointer is on, of those something on the board answers to without a click: a worked-out value, which
/// lights what it was come to from. Held by the editor (`editor.hoveredSpot`), observed.
public struct ShapeSpot: Hashable {
    public let shape: ShapeID
    /// Which part it is, as its plugin knows it.
    public let id: AnyHashable

    public init<ID: Hashable & Sendable>(_ id: ID, on shape: ShapeID) {
        self.shape = shape
        self.id = AnyHashable(id)
    }

    /// A part of what is drawn for a shape, as its plugin gave it (`DecorationHit`, `editor.hoveredPart`).
    init(part: AnyHashable, on shape: ShapeID) {
        self.shape = shape
        id = part
    }
}

/// Which parts of a shape's content the pointer may be on (`ShapeSpot`). As with a popover's part, a press, a drag and a
/// double-click there are the shape's, or its face's: a spot only says where the pointer is. The select tool asks as the pointer
/// moves, with nothing under way, over the shape it would press there, at a point on the shape itself or on a part of what's drawn for it
/// outside (`DecorationHit.part`), when no canvas button or handle is under the pointer and no face there names another shape; never for
/// a shape drawn as a skeleton. A list: each plugin's, the last plugin's first.
public enum ShapeSpots {}

extension ShapeSpots: ExtensionPoint {
    public typealias Contribution = ShapeSpotSource
    public static var owner: PluginID { .selection }
}

/// One plugin's spots: which of them a point on a shape is in. Only the sugar makes one.
@MainActor
public struct ShapeSpotSource {
    let spot: @MainActor (CanvasEditor, AnyShapeRecord, CGPoint) -> ShapeSpot?
}

extension PluginRegistrar {
    /// Parts of shapes this plugin has something to show for while the pointer is on them (see `ShapeSpots`): `at` is given the
    /// shape the select tool would press at a world point, and returns the part there, or nil. Asked as the pointer moves over a
    /// shape, so keep it cheap. What follows the pointer reads `editor.hoveredSpot`.
    public mutating func shapeSpots<Spot: Hashable & Sendable>(at find: @escaping @MainActor (CanvasEditor, AnyShapeRecord, CGPoint) -> Spot?) {
        contribute(ShapeSpotSource { editor, shape, point in find(editor, shape, point).map { ShapeSpot($0, on: shape.id) } }, to: ShapeSpots.self)
    }
}

extension CanvasEditor {
    /// The part of a shape the pointer is on (`ShapeSpots`): where the select tool finds one as the pointer moves, and where a view
    /// that stands in for part of the board says so (a shape's editing view, over the row it is on). Nil anywhere else: it goes
    /// with the hover, as the pointer leaves, a press begins, the tool or the board changes, and where a commit or the shape drawn
    /// as a skeleton took the part away. What lights the shape hovered as a whole leaves it to whoever answers to the part. Setting
    /// one on a shape that isn't on the board shown drops it. Without the Selection plugin, always nil.
    public var hoveredSpot: ShapeSpot? {
        get { selectionState?.hoveredSpot }
        set { selectionState?.hoverSpot(newValue) }
    }

    /// The part of a shape something is shown for now (a worked-out value, lit with what it came from), said by whoever shows it, for
    /// as long as it does, where the pointer is what asked for it. While the pointer is on that shape the hover is the part's: what it shows
    /// of the shape as a whole is left out, its faint outline and its ports, which would stand round what is being looked at and say that
    /// the whole of it is. Observed. Setting one on a shape that isn't on the board shown drops it, as
    /// does its shape leaving the board. Without the Selection plugin, always nil.
    public var heldSpot: ShapeSpot? {
        get { selectionState?.heldSpot }
        set { selectionState?.holdSpot(newValue) }
    }

    /// Whether what is shown is the only light on the board, so the light a hover would give the shape under the pointer waits (what a formula
    /// being written reads, with `heldSpot` on the shape it is about). Observed; false without the Selection plugin.
    public var isHoverHeld: Bool {
        get { selectionState?.isHoverHeld ?? false }
        set { if selectionState?.isHoverHeld != newValue { selectionState?.isHoverHeld = newValue } }
    }

    /// The parts this plugin gave moved, came or went other than through a commit (an answer landed): the select tool looks again
    /// under the pointer, once every service has settled the change being delivered, if one is. Commits do this by themselves.
    public func shapeSpotsDidChange() { selectionState?.lookForSpotOnceSettled() }

    /// The part of what is drawn for a shape that the pointer is on (`DecorationHit.part`, its id the plugin's that draws it), for that plugin
    /// to draw so; whether something answers to the pointer there is a spot's to say (`hoveredSpot`). It comes and goes as the spot does. Nil
    /// on anything else, and without the Selection plugin.
    public var hoveredPart: ShapeSpot? { selectionState?.hoveredPart }

    /// The part of what is drawn for a shape that a press at a world point would be on (`DecorationHit.part`: a value in a tab, the dot of a
    /// color on a chip); nil where it would be on none. What a plugin draws and has pressed beside a shape (a port's dot) gives way to one.
    public func drawnPart(at point: CGPoint) -> ShapeSpot? { selectableHit(at: point).flatMap(partHit(on:)) }

    /// The row of the shape hovered that the pointer is on, where the row stands alone (`PartName.standsAlone`: an API's endpoint):
    /// what is shown for the shape hovered is then that row's (the lights of its own connections). The select tool finds it as the
    /// pointer moves over the shape itself. Nil where the shape is drawn as a skeleton, whose rows are too small to aim at, on the
    /// line that is the shape as a whole (an API's server), on one that heads others or stands for some folded away, on a row read
    /// with its shape (a table's column), on a shape that is all its one row, and on what is drawn for a shape outside it. It goes
    /// with the hover, and a commit or a fold that puts another row under a pointer left at rest changes it. Observed. Without the
    /// Selection plugin, always nil.
    public var hoveredRow: PartAddress? { selectionState?.hoveredRow }

    /// The row a point found is on, where it stands alone (`hoveredRow`).
    func rowHit(on hit: SelectableHit, at point: CGPoint) -> PartAddress? {
        guard hit.isOnShape, let record = document[hit.id], registry.isParted(record.kind), !registry.isAllItsOneRow(record.kind),
              !drawsSkeleton(of: hit.id), let row = shapeContext.geometry(of: hit.id)?.parts.shownFrame(atY: point.y), row.isConnectable,
              registry.standsAlone(part: row.id, of: record) else { return nil }
        return PartAddress(hit.id, part: row.id)
    }

    /// The part a point found is on, of a shape drawn in full.
    func partHit(on hit: SelectableHit) -> ShapeSpot? {
        hit.part.flatMap { drawsSkeleton(of: hit.id) ? nil : ShapeSpot(part: $0, on: hit.id) }
    }

    /// The spot a world point on a shape is in, the last plugin's first: on the shape itself, or on a part of what is drawn for it, drawn in full.
    func spotHit(on hit: SelectableHit, at point: CGPoint) -> ShapeSpot? {
        guard hit.isOnShape || hit.part != nil, let sources = selectionState?.spotSources, !sources.isEmpty, !drawsSkeleton(of: hit.id),
              let record = document[hit.id] else { return nil }
        for source in sources {
            if let spot = source.spot(self, record, point) { return spot }
        }
        return nil
    }
}
