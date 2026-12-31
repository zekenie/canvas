import AppKit
import Palette

public enum OverlaySpace: Sendable {
    /// Drawn with the camera transform on what shapes lie on: before every shape of the board, and again on each shape that holds
    /// shapes (a frame's surface) as that has been painted, so whatever the board paints over it (a card, its name, an arrow) covers
    /// it. `OverlayContext.floor` says which of them it is drawing on, so each mark is drawn once, on the one its shape lies on
    /// (`ShapeContext.container(of:)`). Sizes as `.world`'s.
    case floor
    /// Drawn with the camera transform, after the shapes and their outlines. Sizes meant as view
    /// points are divided by `zoom`.
    case world
    /// Drawn in view points, after everything in world units (and the session's drawing).
    case view
}

/// What a plugin draws over the minimap (`registrar.minimapOverlay`): a mark of its own where outlines, which fill shapes in a color, don't
/// say it. Asked each time the minimap draws, over the shapes and the veil round what the view shows, clipped to its picture. It draws
/// where things are and little more: a few points stand for a card there.
@MainActor
public protocol MinimapOverlay {
    func draw(in context: MinimapContext)
}

/// A minimap being drawn, for a `MinimapOverlay`: its points, y down.
@MainActor
public struct MinimapContext {
    public let cg: CGContext
    public let editor: CanvasEditor
    /// The part of the minimap that is the board's picture.
    public let area: CGRect
    /// What the picture's ground is painted in, which a mark is told from the shapes round it by.
    public let ground: NSColor
    /// Minimap points to a world unit.
    public let scale: CGFloat
    private let origin: CGPoint

    @_spi(Host) public init(cg: CGContext, editor: CanvasEditor, area: CGRect, ground: NSColor, scale: CGFloat, origin: CGPoint) {
        self.cg = cg
        self.editor = editor
        self.area = area
        self.ground = ground
        self.scale = scale
        self.origin = origin
    }

    /// Where a world point is in the minimap.
    public func toMinimap(_ point: CGPoint) -> CGPoint {
        CGPoint(x: area.minX + (point.x - origin.x) * scale, y: area.minY + (point.y - origin.y) * scale)
    }

    public func toMinimap(_ rect: CGRect) -> CGRect {
        CGRect(origin: toMinimap(rect.origin), size: CGSize(width: rect.width * scale, height: rect.height * scale))
    }
}

/// What a plugin wants outlined, from `registrar.outlines`: shapes by their `indicatorPath`, and
/// world rects. The core strokes every plugin's outlines and the hint in one pass, in the accent
/// color (or the one they name, `color`) at a constant screen width, just above the shapes. `faintShapes` are stroked first, wider
/// and lighter (a hover beside a selection; stronger beside `tinted` groups, where it's the shape
/// they're about, unless they outline that themselves, `outlinesSubject`); a shape outlined in full too is stroked only in full. `tinted` groups are
/// stroked before those, in colors of their own. A closed shape's outline is
/// stroked standing off its edge, the same distance for every kind (`CanvasEditor.outlinePath(of:)`,
/// `outlineGap`: 4 view points), and so is a rect, which holds the shapes' own; an open shape's is
/// stroked on its own path. Zoomed out, where shapes are skeletons, an outline is a ring on its frame.
/// Outlines compare equal when all the lists and the color do, so a plugin that keeps what it hands the
/// core can tell whether it changed, and ask for a frame only then.
public struct Outlines: Equatable {
    public var shapes: [ShapeID]
    /// World units.
    public var rects: [CGRect]
    public var faintShapes: [ShapeID]
    /// What is drawn for several shapes (`editor.mergedShapes(at:)`), outlined faintly as `faintShapes` are. It marks none of the shapes
    /// it stands for (`editor.isMarked`): a line for twelve arrows, hovered, is still one line.
    public var faintMerged: [MergedShapes]
    /// Shapes outlined in colors of their own, each group stroked under every other outline.
    public var tinted: [TintedOutlines]
    /// Whether one of the `tinted` groups is what the others are about (a pin's ring): a faint outline beside them is then only a hover, as
    /// light as with none.
    public var outlinesSubject: Bool
    /// The color `shapes` and `rects` are stroked in, nil for the accent (the selection's, quieter while the
    /// canvas hasn't the keyboard). Every plugin's are stroked in one pass, in the color they name when every
    /// plugin that outlines any names that one, else in the accent; the hint goes with them.
    public var color: NSColor?
    /// The board drawn quieter but for some shapes, nil for as it is: what a plugin that lights some shapes and wants the rest
    /// to recede asks for. Every plugin's are joined (`Dimming`), and a session that hides outlines hides it too.
    public var dim: Dimming?
    /// Shapes that are drawn as they are whatever dims the board: what a plugin that lights a part of a shape by its own drawing asks for.
    /// It dims nothing itself, so where no plugin does it changes nothing.
    public var undimmed: [ShapeID]
    public init(shapes: [ShapeID] = [], rects: [CGRect] = [], faintShapes: [ShapeID] = [], faintMerged: [MergedShapes] = [],
                tinted: [TintedOutlines] = [], outlinesSubject: Bool = false, color: NSColor? = nil, dim: Dimming? = nil, undimmed: [ShapeID] = []) {
        self.shapes = shapes
        self.rects = rects
        self.faintShapes = faintShapes
        self.faintMerged = faintMerged
        self.tinted = tinted
        self.outlinesSubject = outlinesSubject
        self.color = color
        self.dim = dim
        self.undimmed = undimmed
    }
}

/// The shapes a dim keeps (`Outlines.dim`), each with how much of the way from dimmed to drawn as it is: 1 is as it is, 0 as
/// quiet as a shape that isn't named. Every other shape in view is drawn at the core's opacity for a dimmed shape
/// (`Style.dimmedOpacityDark`, `dimmedOpacityLight`: 30% on the dark canvas, 45% on the light, never a plugin's), and a shape
/// with a strength between is drawn between them, in one of ten steps. The grid, the outlines and what overlays draw are never
/// dimmed.
///
/// Drawn in four steps, each in paint order, over the shapes in view only (a frame with no dim costs nothing more): first the
/// kept shapes that hold shapes on this board (a frame), at their strength, so what they hold is drawn over them; then every
/// shape that isn't kept, in one layer at the dimmed opacity; then the kept shapes with a strength under 1, in ten bands of
/// strength, faintest first, a layer each; then the kept shapes at 1. No shape is dimmed twice, and a kept frame stays behind
/// what it holds, dimmed or not.
///
/// Several plugins' dims are one: the union of what they keep, each shape at the strongest strength any of them gives it, and the
/// rest as quiet as the quietest of them has it, so a dim on its way out (`rest`) gives way to one that is there.
///
/// What overlays draw for a shape (its chips and pills, Adornments') is left as it is, unless the dim asks for it to go with the
/// shape (`dimsAdornments`): a dim that is about the shapes alone (a hover's reach) keeps the board's chips as they were, and one
/// that makes the rest of the board recede (what an answer came from) takes them along.
public struct Dimming: Equatable {
    /// The shapes drawn as they are or nearly, each with its strength, 0 to 1. A strength that isn't a number or is infinite is 0
    /// (set here, in `init` and `joined(with:)`, and read as 0 by the frame whatever a plugin writes to it later).
    public var focus: [ShapeID: CGFloat]
    /// How much of the way from dimmed to drawn as it is every other shape is drawn at, 0 to 1: 0, as quiet as a dim makes a shape,
    /// but while the dim comes or goes, which a plugin fades by this and the strengths of what it keeps, naming no other shape.
    public var rest: CGFloat
    /// Whether the chips and pills of a dimmed shape are drawn at the opacity the shape is (`OverlayContext.dimmedOpacity(of:)`).
    public var dimsAdornments: Bool
    public init(focus: [ShapeID: CGFloat], rest: CGFloat = 0, dimsAdornments: Bool = false) {
        self.focus = Self.sanitized(focus)
        self.rest = rest.isFinite ? min(max(rest, 0), 1) : 0
        self.dimsAdornments = dimsAdornments
    }

    /// The union of two dims: each shape either keeps at the stronger of its strengths, the rest at the fainter of theirs.
    func joined(with other: Dimming) -> Dimming {
        guard !other.focus.isEmpty else { return self }
        guard !focus.isEmpty else { return other }
        var joined = Self.sanitized(focus)
        for (id, strength) in Self.sanitized(other.focus) where strength > joined[id] ?? -1 { joined[id] = strength }
        return Dimming(finite: joined, rest: min(rest, other.rest), dimsAdornments: dimsAdornments || other.dimsAdornments)
    }

    private init(finite focus: [ShapeID: CGFloat], rest: CGFloat, dimsAdornments: Bool) {
        self.focus = focus
        self.rest = rest
        self.dimsAdornments = dimsAdornments
    }

    /// The opacity a shape is drawn at under this dim, 1 for one drawn as it is: a kept shape's strength in one of `Style.dimBands`
    /// steps between `floor`, the dimmed opacity, and 1; that of one that isn't kept, `rest` of the way.
    @MainActor
    func opacity(of id: ShapeID, floor: CGFloat) -> CGFloat {
        guard let kept = focus[id] else { return restOpacity(floor: floor) }
        return Self.opacity(ofStrength: kept, floor: floor) ?? 1
    }

    /// The opacity every shape that isn't kept is drawn at: `floor`, or on its way to 1 (`rest`).
    func restOpacity(floor: CGFloat) -> CGFloat { floor + (1 - floor) * rest }

    /// The opacity a kept shape's strength is drawn at, nil for one drawn as it is; a strength that isn't a number is 0.
    @MainActor
    static func opacity(ofStrength strength: CGFloat, floor: CGFloat) -> CGFloat? {
        let kept = strength.isFinite ? min(max(strength, 0), 1) : 0
        guard kept < Style.dimFullStrength else { return nil }
        let steps = Style.dimBands
        return floor + (1 - floor) * (CGFloat(min(steps - 1, Int(kept * CGFloat(steps)))) + 0.5) / CGFloat(steps)
    }

    /// `focus` with every strength that isn't finite made 0: one pass over the strengths, and nothing copied when all are finite.
    private static func sanitized(_ focus: [ShapeID: CGFloat]) -> [ShapeID: CGFloat] {
        guard focus.values.contains(where: { !$0.isFinite }) else { return focus }
        return focus.mapValues { $0.isFinite ? $0 : 0 }
    }
}

/// Shapes a plugin outlines in a color of its own (`Outlines.tinted`), stroked under every other
/// outline, the faint ones and the full ones, so a selected shape's accent line shows over its tint.
/// `ring` 0 is where the selection's outline stands; each ring after it stands a line and a gap
/// further out (4 view points), so a shape in two groups shows both, one ring inside the other. A
/// shape that's outlined in full too (selected, or the hint) has its tint one ring further out
/// than it says, clear of the selection's line, which would cover most of ring 0. An open shape (an
/// arrow) has no inside to stand off from: it's stroked on its own path whatever its ring, and a
/// kind drawn as a line (`StrokedShape`) has it covered, as wide as the line is on screen and a
/// point more, so the shape's own line isn't left to stripe it. A group may light rows of shapes too
/// (`parts`), inside them. The core knows no meaning of the color or the group: what a plugin says it
/// is, it strokes.
public struct TintedOutlines: Equatable {
    public var color: NSColor
    public var shapes: [ShapeID]
    /// Rows lit in the group's color, whether or not their shapes are outlined in it: each row's rect, from its shape's kept
    /// geometry, a little inside it, rounded, stroked thinly and filled so faintly that its words read as they did
    /// (`Style.tintedPart…`). It lies on its shape, whose paper may be light on the dark canvas, so a plugin that fades one gives a
    /// translucent color, not one mixed toward the canvas. Only a row the shape shows (one folded away lights nothing), of a shape
    /// drawn in full: zoomed out, where shapes are skeletons, the shape's own outline says it.
    public var parts: [PartAddress]
    public var ring: Int
    /// The line's width in view points; nil for the core's (`Style.tintedIndicatorWidth`, 2). A plugin that lights some shapes
    /// more than others draws a thicker line for the stronger (Neighbors' reach). Where a ring stands is the ring's, whatever
    /// the width: a line and a gap further out for each, so a wide line in ring 0 lies over the gap before ring 1.
    public var width: CGFloat?
    /// Drawn in dashes (`Style.dashOn` on, `Style.dashOff` off, view points whatever the zoom), along the same path and in the same
    /// ring as a full line: a closed shape's dashes go round it evenly, and zoomed out its ring on the frame is dashed too. An
    /// open shape's (an arrow's) are in place of its own line: what the shape draws along the path isn't drawn, so there is no
    /// full line between the dashes, and the rest of it (an arrow's words) is as it was.
    public var dashed: Bool
    /// Only the line of a shape drawn as one, not what its outline has besides (`StrokedShape.linePath`): an arrow lights as a line
    /// to follow, with no frame round its words. Dashes are always the line's alone; a closed shape, and a skeleton, are outlined
    /// as they are either way.
    public var linesAlone: Bool
    public init(color: NSColor, shapes: [ShapeID], parts: [PartAddress] = [], ring: Int = 0, width: CGFloat? = nil, dashed: Bool = false,
                linesAlone: Bool = false) {
        self.dashed = dashed
        self.linesAlone = linesAlone
        self.color = color
        self.shapes = shapes
        self.parts = parts
        self.ring = ring
        self.width = width
    }
}

/// Something a plugin draws above every shape (status outlines, hints). Shapes never
/// know about it. Each overlay draws with a fresh graphics state. If what it draws changes other
/// than through the document or the editor's own state (on a timer, say), call
/// `editor.setNeedsDisplay()`.
@MainActor
public protocol CanvasOverlay {
    var space: OverlaySpace { get }
    func draw(in context: OverlayContext)

    /// Whether what it draws on a shape goes with it while it is raised off the board (`registrar.raisesShapes`): it then draws once for the
    /// board and again for each shape that is up, through that one's transform, finding the ones to draw for with
    /// `OverlayContext.paintOrder(in:)` and `draws(_:)`. Default: false, and what it draws stays where the shape lies, under it.
    var followsRaisedShapes: Bool { get }
}

extension CanvasOverlay {
    public var followsRaisedShapes: Bool { false }
}

@MainActor
public struct OverlayContext {
    public let cg: CGContext
    public let editor: CanvasEditor
    public let shapes: ShapeContext
    /// What the view shows, in world units. An overlay that draws for some shapes goes through
    /// `paintOrder(in:)` with this, grown by however far past its shapes it draws (and by
    /// `worldDrawingReach` if it follows drawing offsets), rather than through every shape.
    public let visibleRect: CGRect
    /// Whether this frame draws shapes as skeletons (`CanvasEditor.drawsSkeletons`): an overlay
    /// that shows what a shape holds (its title's text) draws it simply too, or not at all, and
    /// the shape being edited is drawn in full (`drawsSkeleton(of:)`).
    public let drawsSkeletons: Bool
    /// The frame's tinted outlines, if it has any: what `tintedOutset(of:)` reads.
    let tintedRings: TintedRings?
    /// The dim this frame draws (`Outlines.dim`), nil where it draws none: the camera is moving, or no plugin dims the board.
    let dim: Dimming?
    /// What this frame doesn't draw as itself (`ShapeMerging`), nil where every shape is.
    let leftOut: LeftOutShapes?
    /// The shapes waiting to be placed (`editor.placeLater`), where this frame draws them (faint, over the
    /// board's shapes): an overlay that decorates shapes from what they hold (a title's pill) decorates
    /// these too, in `drawingPending`, laid out in `pendingContext`. Empty while none wait.
    public let pendingShapes: [AnyShapeRecord]
    /// A context that lays out `pendingShapes` where they're drawn, as shapes of the file (their geometry,
    /// by id); the frame's own (`shapes`) while none wait.
    public let pendingContext: ShapeContext
    /// For an overlay of the floor (`OverlaySpace.floor`): the shape holding shapes it is drawn on now, nil for the board itself. Nil
    /// for every other overlay.
    public internal(set) var floor: ShapeID?
    /// Which shapes what is drawn now is for, while some are raised off the board; nil while none is, for all of them.
    var pass: FramePass?
    public var zoom: CGFloat { shapes.zoom }

    /// The opacity the frame draws a shape at, for what an overlay draws about it to go with it: a shape the board's dim recedes is
    /// drawn at the core's opacity for one, a kept shape between that and 1 by its strength. 1 for every shape where the frame has no
    /// dim, or the dim doesn't ask for it (`Dimming.dimsAdornments`). Adornments' chips follow it.
    public func dimmedOpacity(of id: ShapeID) -> CGFloat {
        guard let dim, dim.dimsAdornments else { return 1 }
        return dim.opacity(of: id, floor: NSAppearance.currentDrawing().isDark ? Style.dimmedOpacityDark : Style.dimmedOpacityLight)
    }

    /// The opacity a shape the frame's dim doesn't keep is drawn at, for a line an overlay draws that no shape carries and nothing
    /// lights, to go with the rest of the board; 1 where the frame has no dim.
    public var dimmedRestOpacity: CGFloat {
        guard let dim else { return 1 }
        return dim.restOpacity(floor: NSAppearance.currentDrawing().isDark ? Style.dimmedOpacityDark : Style.dimmedOpacityLight)
    }

    /// How strong the frame draws a shape at a world point, for what an overlay draws of it there to go with it: under 1 for one that
    /// fades out of the view (`ShapeMerging`), 1 for a marked one and every other.
    public func opacity(of id: ShapeID, at point: CGPoint) -> CGFloat {
        guard let leftOut, case let opacity = leftOut.merging.opacity(of: id, at: point), opacity < 1 else { return 1 }
        return leftOut.marks.contains(id) ? 1 : opacity
    }

    /// Paints the canvas's own ground in a path, opaque, with no dots: under what an overlay draws faint (`dimmedOpacity(of:)`) over its
    /// shape's outline, which would run through it. What is drawn on it then comes to the color the faint shape has beside it.
    public func fillGround(_ path: CGPath) {
        cg.saveGState()
        cg.addPath(path)
        cg.setFillColor(Style.canvasBackground.cgColor)
        cg.fillPath()
        cg.restoreGState()
    }

    /// Draws as the shapes waiting to be placed are drawn: faint (the core's opacity for them), as one
    /// layer. What an overlay draws for `pendingShapes` goes in here.
    public func drawingPending(_ draw: () -> Void) {
        CanvasEditor.drawingPending(in: cg, draw)
    }

    /// Whether this frame draws the shape as a skeleton: `drawsSkeletons`, but for the shape being
    /// edited, and the stand-in it's edited through.
    public func drawsSkeleton(of id: ShapeID) -> Bool { drawsSkeletons && id != editor.editingShapeID && id != editor.editingStandIn }

    /// How far from where it is a shape is drawn (`editor.setDrawingOffset`), in world units: an
    /// overlay that decorates a shape moves its decoration by this, so it stays with the shape.
    public func worldDrawingOffset(of id: ShapeID) -> CGPoint {
        let offset = editor.drawingOffset(of: id)
        return offset == .zero ? .zero : CGPoint(x: offset.x / zoom, y: offset.y / zoom)
    }

    /// The farthest any shape is drawn from where it is now, along either axis, in world units:
    /// zero unless a drawing offset is set. An overlay that culls with `visibleRect` and moves its
    /// decorations by `worldDrawingOffset(of:)` grows the rect by this too, so a shape shaken into
    /// view from just outside it is decorated there. It looks at only the shapes drawn away from
    /// where they are.
    public var worldDrawingReach: CGFloat { editor.worldDrawingReach }

    /// How far, in view points, the outermost ring of tinted outlines (`Outlines.tinted`) the canvas
    /// draws round a closed shape this frame stands beyond ring 0, where the selection's line is:
    /// zero for a shape with none, with one, or open (an arrow's tint is on its line whatever its
    /// ring), else a ring's width and gap (4) for each ring past the first, counting the one further
    /// out of a shape that's outlined in full too. What an overlay that decorates a closed shape
    /// outside its outline adds to its distance, so it stands outside the tint and not over it
    /// (Validation's ring). Worked out when first asked, for every shape the groups name, and not
    /// for a frame that's asked nothing.
    public func tintedOutset(of id: ShapeID) -> CGFloat {
        guard let ring = tintedRings?.outermostRing(of: id), ring > 0, shapes.geometry(of: id)?.isClosed == true else { return 0 }
        return CGFloat(ring) * Style.tintedRingPitch
    }

    /// The farthest `tintedOutset(of:)` could be for any shape this frame, in view points, without
    /// a look at each: an overlay that culls shapes by how far its decoration reaches grows its rect
    /// by it.
    public var greatestTintedOutset: CGFloat {
        CGFloat(tintedRings?.greatestRing ?? 0) * Style.tintedRingPitch
    }
}
