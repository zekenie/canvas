import AppKit
import Canvas
import Geometry
import Palette
import Publishing
import Titles

/// On the main actor as a whole, so its drawing helpers share the protocol's isolation.
@MainActor
struct ReferenceDefinition {}

/// A capsule, the whole frame, so its outline is its edge (a rounded box, which the core stands off
/// its edge by arithmetic). Its look is `ReferenceLook`'s, from what it stands for now.
extension ReferenceDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Reference>, in context: RenderContext) {
        // The service once: a frame draws a thousand pills.
        let state = context.service(ReferenceState.self)
        let standing = condition(of: shape, state: state, in: context)
        let handsOff = context.isEditing && state?.isHandingOff(shape.id) == true
        // The place and the colors it wears are kept with the condition, so a frame looks up neither for a pill again.
        let colors = state?.drawnColors(of: shape, standing)
        // A mirror: the mat and its original under the pill, which is drawn over them as ever.
        if shape.props.look == .mirror { _ = drawMirror(shape, colors: colors, state: state, skeleton: false, in: context) }
        let look = context.isEditing ? ReferenceLook(editing: standing, handsOff: handsOff, colors: colors)
            : ReferenceLook(standing, mismatch: state?.drawnMismatch(of: shape.id) != nil,
                            place: state?.drawnPlace(for: standing, of: shape), colors: colors)
        draw(look, in: shape.frame, editing: context.isEditing, context)
    }

    /// A pill's frame is its box; a mirror's, the pill and the mat it's laid out in (`LaidOutBox`). A mirror of a shape with parts
    /// (a table's columns) lends them where it draws them (`shownParts`), so an end bound to one of them (a key through the
    /// pill for the table) meets the row drawn in the body, a pill listing none meets the pill whole, at the middle of a side.
    func geometry(of shape: ShapeRecord<Reference>, in context: ShapeContext) -> ShapeGeometry {
        let frame = context.frame(of: shape)
        let shown = Self.shownParts(of: shape, in: context)
        return ShapeGeometry(outline: frame.polygon, bounds: frame, parts: shown.parts, entries: shown.entries.isEmpty ? ShapeEntry.around(frame) : shown.entries,
                             line: shown.line, isMetLevel: Self.mat(of: shape, in: context) == nil)
    }

    /// A pill's capsule; a mirror's laid-out frame, its corners the mat's.
    func indicatorPath(of shape: ShapeRecord<Reference>, in context: ShapeContext) -> CGPath {
        guard let mat = Self.mat(of: shape, in: context) else { return ReferenceStyle.capsule(shape.frame) }
        let frame = CGRect(x: mat.minX, y: shape.frame.minY, width: mat.width, height: mat.maxY - shape.frame.minY)
        let radius = ReferenceStyle.mirrorRadius
        return CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    /// A pill is hit inside its box; a mirror on its pill or its mat, not beside the pill above the mat.
    func hitTest(_ point: CGPoint, on shape: ShapeRecord<Reference>, in context: ShapeContext) -> Bool {
        guard let mat = Self.mat(of: shape, in: context) else { return polygonContains(shape.frame.polygon, point) }
        return mat.contains(point) || ReferenceStyle.capsule(shape.frame).contains(point)
    }

    /// The mat of a reference laid out as a mirror (its kept laid-out frame, under the pill's middle); nil for a pill, and for
    /// a mirror that shows nothing now, which is laid out as its pill.
    static func mat(of shape: ShapeRecord<Reference>, in context: ShapeContext) -> CGRect? {
        guard shape.props.look == .mirror else { return nil }
        let frame = context.frame(of: shape), pill = shape.frame
        guard frame != pill, frame.maxY > pill.midY else { return nil }
        return CGRect(x: frame.minX, y: pill.midY, width: frame.width, height: frame.maxY - pill.midY)
    }
}

/// Zoomed out, one square fill with the pill's name on it: no rounding, no symbol, so rects batch. A pill wearing its original's color is a block
/// of that color's `solid` at 50% over the canvas, a lighter one when it stands for nothing; a neutral pill is gray, and a
/// lighter gray when it stands for nothing. Whether it stands for something is a dictionary hit and a public check
/// (`ReferenceCondition.standsForNothing`), and its colors are kept (`ReferenceState.skeletonColors`); only one that does, on a
/// block tall enough to read (about 20%), has its name, the kept condition's label, written on it; one that stands for nothing, and an empty one, has none.
extension ReferenceDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<Reference>, in context: RenderContext) {
        let cg = context.cg
        let state = context.service(ReferenceState.self)
        let asks = shape.props.mode == .dynamic
        let nothing = ReferenceCondition.standsForNothing(shape.props, status: asks ? state?.answer(of: shape.id) : nil,
                                                          registry: context.shapes.registry, lookup: { context.shape(inFile: $0) })
        // A mirror zoomed out: its mat and its original's skeleton, quieted, with the original's name on it as on its own board (Titles'
        // cover), or under the pill's block where it has none there.
        if shape.props.look == .mirror, drawMirror(shape, colors: state?.skeletonColors(of: shape), state: state, skeleton: true, in: context),
           state?.editor.hasTitleCover(shape.id) == true { return }
        if let colors = state?.skeletonColors(of: shape) {
            cg.setFillColor(colors.parts(dark: ReferenceStyle.surface.dark).skeleton)
            cg.setAlpha(nothing ? ReferenceStyle.missingStrength : 1)
            cg.fill(shape.frame)
            cg.setAlpha(1)
            guard !nothing else { return }
            writeName(of: shape, state: state, over: ReferenceStyle.skeletonInk(over: colors.parts(dark: ReferenceStyle.surface.dark).skeleton, dark: ReferenceStyle.surface.dark),
                      in: context)
            return
        }
        cg.setFillColor((nothing ? ReferenceStyle.skeletonMissingFill : ReferenceStyle.skeletonFill).cgColor)
        cg.fill(shape.frame)
        guard !nothing else { return }
        writeName(of: shape, state: state, over: ReferenceStyle.skeletonNameInk, in: context)
    }

    /// The name the pill stands for, centered on its block, where the block is tall enough to read it (about 20% and up) and the pill
    /// stands for something: the kept condition's label, so nothing is worked out twice between frames. Its line is kept by name.
    private func writeName(of shape: ShapeRecord<Reference>, state: ReferenceState?, over ink: NSColor, in context: RenderContext) {
        let zoom = context.zoom
        guard shape.frame.height * zoom >= ReferenceStyle.skeletonNameHeight else { return }
        let look = ReferenceLook(condition(of: shape, state: state, in: context)), name = look.label
        guard !name.isEmpty, !look.isPlaceholder else { return }
        let names = ReferenceStyle.skeletonNames, most = ReferenceStyle.skeletonNameSize, room = shape.frame.width * zoom - ReferenceStyle.skeletonNameRoom
        var words = names.line(name)
        var size = min(most, room / words.width * most)
        if size < ReferenceStyle.skeletonNameLeast {
            size = ReferenceStyle.skeletonNameLeast
            guard let cut = names.cut(words, to: room / size * most) else { return }
            words = cut
        }
        let scale = size / most / zoom
        context.cg.setFillColor(ink.cgColor)
        names.draw(words, from: CGPoint(x: shape.frame.midX - words.width * scale / 2, y: shape.frame.midY), scale: scale, in: context.cg)
    }
}

/// A mirror grows when it's expanded: what is below it in its container or on its board is pushed down by as much, in the
/// step, as a table gaining a row does (`Transaction.makeRoom()`), and is where it was once it's collapsed. Only a write pushes: an original
/// that grows lays the mirror out larger with no commit of its own, which leaves the neighbors where they are.
extension ReferenceDefinition: MakesRoomAsItGrows {
    func opened(_ shape: ShapeRecord<Reference>) -> Set<String> { shape.props.look == .mirror ? ["mirror"] : [] }
}

/// Never public: nothing could stand for one, and a reference stands for others.
extension ReferenceDefinition: NeverPublic {}

/// A pill placed and left empty is thrown away, as an empty text shape is in tldraw: nothing was
/// asked of it. One that stands for something, or has words, is kept.
extension ReferenceDefinition: Editable {
    func makeEditingView(for shape: ShapeRecord<Reference>, context: EditContext<Reference>) -> EditingView {
        let editor = ReferenceEditor(reference: shape, context: context)
        return EditingView(view: editor, firstResponder: editor.textView)
    }

    func discardsWhenEditingEnds(_ props: Reference) -> Bool { props.mode == .empty }

    /// The pill's own editor is over the pill, a mirror's too (its original is edited through it, `ShowingShapes`).
    func editingFrame(of shape: ShapeRecord<Reference>, in context: ShapeContext) -> CGRect? { shape.frame }

    var editingStepName: String? { ReferenceStyle.editReference }
}

/// A reference made from properties (the command line's `draw`: a `query:`) is fitted as the writers
/// would have left it: as wide as what it says, 32 tall. A direct pill already wider than its label
/// asks, and not at the width it was placed at, was fitted by a pick with its note's board after the
/// name (`ReferenceEdits.pick`), a room props can't name and this can't know; it keeps that width.
extension ReferenceDefinition: DerivedProps {
    func derive(_ props: inout Reference) {
        let keeps = props.mode == .direct && props.frame.width > ReferenceEdits.width(of: props)
            && props.frame.width != ReferenceStyle.defaultWidth
        if keeps { props.frame.size.height = ReferenceStyle.height } else { ReferenceEdits.fit(&props) }
    }
}
