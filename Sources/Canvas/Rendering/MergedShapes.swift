import CoreGraphics

// Shapes drawn for the distance they are seen from (`registrar.mergesShapes`). Zoomed out, twelve arrows between two frames whose
// rows can't be made out say less, each on its own, than one line does for all of them. A plugin says which shapes aren't drawn as
// themselves with the camera where it is, and draws one thing for several of them; the core leaves those shapes out of what it
// draws, hits and has read out, but for the marked ones (`editor.isMarked`: selected, hovered, lit, edited, handled, or with
// something of another plugin's drawn on them), which are always drawn as themselves, in their own places. It knows no kind: which
// shapes these are is the plugin's.
//
// `ShapeGeometry.isHidden` is another thing: a shape drawn as part of another wherever it is seen from, which its kept geometry
// says. This follows the camera, so it is asked anew as the camera moves, and lays no shape out again.

/// How a plugin has the shapes of the board shown drawn with the camera where it is (`registrar.mergesShapes`).
@MainActor
public protocol ShapeMerging: AnyObject {
    /// Whether the shape isn't drawn as itself: something is drawn for it and others, or nothing is, where it can't be made out.
    /// Asked of every shape in view, several times a frame.
    func leavesOut(_ id: ShapeID) -> Bool

    /// How strong a shape drawn as itself is at a world point, from 0 to 1: under 1 for one its kind draws fading out of the view.
    /// What overlays draw for it there goes with it (`OverlayContext.opacity(of:at:)`).
    func opacity(of id: ShapeID, at point: CGPoint) -> CGFloat

    /// What is drawn for several shapes and may show in a world rect, back to front.
    func merged(in rect: CGRect) -> [MergedShapes]

    /// The front-most of them within reach of a world point.
    func merged(at point: CGPoint) -> MergedShapes?

    /// The one that stands for a shape left out; nil for none.
    func merged(for id: ShapeID) -> MergedShapes?

    /// The shapes in a container, at any depth, while what joins them to the rest of the board is drawn at its border (a frame seen from
    /// afar), so that the pointer on it is on them all. Empty for a container whose shapes are joined each on its own, and for any other.
    func shapesSeen(as container: ShapeID) -> [ShapeID]

    /// Draws what of them runs over a shape that holds shapes (a frame's surface), each at `opacity` of its strength: called as that
    /// container has been painted, so whatever the board paints over it covers them. Nil for what runs over none, painted before every
    /// shape. Where containers lie one in another, what is there runs over the top one.
    func draw(over container: ShapeID?, in context: OverlayContext, opacity: CGFloat)
}

/// One thing drawn for several shapes (`ShapeMerging`): a line for twelve arrows. It is pointed at, clicked and heard as one, and a
/// click selects every shape it stands for.
public struct MergedShapes: Equatable {
    /// The shapes it stands for, back to front; never none.
    public let shapes: [ShapeID]
    /// The way it takes, in world units, and how wide it is drawn, in view points: what outlines it while it is hovered.
    public let path: CGPath
    public let width: CGFloat
    /// What VoiceOver calls it ("12 arrows, from Canvas to Geometry"), worked out when asked.
    @MainActor public var title: String { titled() }
    private let titled: @MainActor () -> String

    public init(shapes: [ShapeID], path: CGPath, width: CGFloat, title: @autoclosure @escaping @MainActor () -> String) {
        self.shapes = shapes
        self.path = path
        self.width = width
        titled = title
    }

    public static func == (a: MergedShapes, b: MergedShapes) -> Bool { a.shapes == b.shapes && a.width == b.width && a.path == b.path }
}

extension PluginRegistrar {
    /// How the board's shapes are drawn for the distance they are seen from (`ShapeMerging`): `merging` gives it as of the board, the
    /// camera and the view's size as it is asked, several times a frame, and nil while every shape is drawn as itself, when a frame
    /// costs nothing more. At most one plugin may claim it (Arrows, in the shipped app).
    public mutating func mergesShapes(_ merging: @escaping @MainActor (CanvasEditor) -> (any ShapeMerging)?) {
        contribute(merging, to: CorePoints.Merging.self)
    }

    /// The shapes this plugin draws something on (an issue's ring, a hit of Find's), so that they are drawn as themselves whatever merges
    /// shapes: marked (`editor.isMarked`), as the ones outlined are with no more said. Asked of each shape left out or fading in view,
    /// each frame, so a lookup and no more.
    public mutating func marksShapes(_ isMarked: @escaping @MainActor (_ editor: CanvasEditor, _ shape: ShapeID) -> Bool) {
        contribute(isMarked, to: CorePoints.Marks.self)
    }
}

extension CanvasEditor {
    /// The front-most of what is drawn for several shapes under a world point, whatever shape is there too: `shape(at:where:)` is asked
    /// first. Nil for none.
    public func mergedShapes(at point: CGPoint) -> MergedShapes? { merging?.merged(at: point) }

    /// What is drawn for several shapes in a world rect, back to front.
    public func mergedShapes(in rect: CGRect) -> [MergedShapes] { merging?.merged(in: rect) ?? [] }

    /// What is drawn for a shape and others now; nil for a shape nothing stands for.
    public func mergedShapes(for id: ShapeID) -> MergedShapes? { merging?.merged(for: id) }

    /// The shapes a container is seen as with the camera where it is, beside itself: what a plugin that shows something of the shape under
    /// the pointer (its neighbors) shows of them too. Empty for one that is seen as itself alone, and for any other shape.
    public func shapesSeen(as container: ShapeID) -> [ShapeID] { merging?.shapesSeen(as: container) ?? [] }

    /// Whether a plugin leaves the shape out with the camera where it is (`ShapeMerging`), marked or not: one it does is drawn as itself
    /// only while it is marked.
    public func isLeftOut(_ id: ShapeID) -> Bool { merging?.leavesOut(id) ?? false }

    /// Whether something marks the shape, so it is drawn as itself, at full strength, wherever it is seen from: it is outlined
    /// (selected, the hint, hovered, in a tinted group) or kept by a dim, even while a session hides both, or edited, or changed by
    /// the session under way (`Session.touching`), or a plugin draws something on it (`registrar.marksShapes`).
    public func isMarked(_ id: ShapeID) -> Bool { marks.contains(id) }

    /// What VoiceOver's element for a shape stands for, where the shape isn't drawn as itself: what is drawn for it and others. Nil
    /// for a shape that is its own element.
    @_spi(Host) public func mergedShapes(spokenBy id: ShapeID) -> MergedShapes? {
        guard let leftOut, leftOut.contains(id) else { return nil }
        return leftOut.merging.merged(for: id)
    }

    /// What merges shapes now, nil while every shape is drawn as itself. A picture of some of a board's shapes (`drawnShapes`) draws
    /// them as they are.
    var merging: (any ShapeMerging)? { drawnShapes == nil ? registry.merging?(self) : nil }

    /// What isn't drawn as itself now, nil for nothing: the frame's, while one is drawn.
    var leftOut: LeftOutShapes? {
        if let frameLeftOut, !isAskingMarks { return frameLeftOut.shapes }
        return merging.map { merging in LeftOutShapes(merging: merging, marks: { [unowned self] in marks }) }
    }

    /// The shapes marked now: the frame's while one is drawn, else asked of every plugin that draws on shapes.
    private var marks: MarkedShapes {
        isAskingMarks ? MarkedShapes() : frameLeftOut?.shapes?.marks ?? MarkedShapes(joinedOutlines, in: self)
    }

    /// Asks a plugin what it outlines, paints on or raises. One that asks what is drawn to say so (`paintOrder(in:)`) is answered as if nothing
    /// were marked: what is marked is what is being asked.
    func askingMarks<Answer>(_ ask: () -> Answer) -> Answer {
        let wasAsking = isAskingMarks
        isAskingMarks = true
        defer { isAskingMarks = wasAsking }
        return ask()
    }
}

/// The shapes that aren't drawn as themselves now (`ShapeMerging`), but for the marked ones, which are worked out when first asked for.
@MainActor
final class LeftOutShapes {
    let merging: any ShapeMerging
    private(set) lazy var marks = marked()
    private let marked: () -> MarkedShapes
    /// Whether each shape its plugin leaves out is, as asked so far: a frame asks of the same shapes many times over.
    private var answers: [ShapeID: Bool] = [:]

    init(merging: any ShapeMerging, marks: @escaping () -> MarkedShapes) {
        self.merging = merging
        marked = marks
    }

    /// Whether the shape isn't drawn as itself at all.
    func contains(_ id: ShapeID) -> Bool {
        guard merging.leavesOut(id) else { return false }
        if let known = answers[id] { return known }
        let isLeftOut = !marks.contains(id)
        answers[id] = isLeftOut
        return isLeftOut
    }
}

/// The frame being drawn's `LeftOutShapes`: nil in it while every shape is drawn as itself.
struct FrameLeftOut {
    let shapes: LeftOutShapes?
}

/// The shapes something marks (`CanvasEditor.isMarked`), to look a shape up in: a long list's are a set kept from frame to frame
/// (`OutlineMembers`), so with every shape selected a lookup costs what it does with one.
@MainActor
struct MarkedShapes {
    private static let fewAtMost = 8
    private var few: [ShapeID] = []
    private var many: [Set<ShapeID>] = []
    private var tinted: [ShapeID: Int] = [:]
    private var kept: [ShapeID: CGFloat] = [:]
    private var touched: Set<ShapeID> = []
    /// Whether a plugin draws something on a shape.
    private var isDrawnOn: (ShapeID) -> Bool = { _ in false }

    init() {}

    init(_ outlines: Outlines, in editor: CanvasEditor) {
        few = [editor.hintedShapeID, editor.dropTargetID, editor.editingShapeID, editor.editingStandIn].compactMap { $0 }
        for list in [outlines.shapes, outlines.faintShapes] {
            if list.count <= Self.fewAtMost { few += list } else { many.append(editor.outlineMembers.members(of: list)) }
        }
        if !outlines.tinted.isEmpty { tinted = editor.outlineMembers.outermostRings(of: outlines.tinted) }
        kept = outlines.dim?.focus ?? [:]
        touched = editor.session?.touching ?? []
        let marks = editor.registry.marks, painted = PaintedShapes(editor)
        if !marks.isEmpty { isDrawnOn = { [unowned editor] id in marks.contains { $0(editor, id) } || !painted.paints(on: id).isEmpty } }
        else if !painted.isEmpty { isDrawnOn = { !painted.paints(on: $0).isEmpty } }
    }

    func contains(_ id: ShapeID) -> Bool {
        few.contains(id) || tinted[id] != nil || kept[id] != nil || touched.contains(id) || many.contains { $0.contains(id) } || isDrawnOn(id)
    }
}
