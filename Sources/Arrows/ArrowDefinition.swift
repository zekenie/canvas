import AppKit
import Canvas
import Colors
import Connections
import ContextMenus
import Geometry
import LanguageRules
import Mentions
import Publishing
import Selection
import Types

/// Arrows as a shape kind: no box; handles; their own translation; painted just above the
/// highest shape they're bound to. Each capability is its own extension.
@MainActor
struct ArrowDefinition {
    func arrowGeometry(_ arrow: Arrow, in context: ShapeContext) -> ArrowGeometry {
        let connectables = Connectables(shapes: context)
        return ArrowGeometry(arrow: arrow, strokeWidth: ArrowStyle.strokeWidth) { connectables[$0] }
    }
}

/// Nothing binds to an arrow, so a stand-in for one would mean nothing: an arrow is never public, and holds no `private`.
extension ArrowDefinition: NeverPublic {}

extension ArrowDefinition: ShapeDefinition {
    /// Draws in world coordinates; the caller has already applied the camera transform. With a
    /// label, the body (heads and all) is cut where it is, and its text is drawn there; while it's
    /// edited, the editing view draws the text, over the cut, an empty label's too. One whose look is
    /// faint (`ConnectionLook.isFaint`) is drawn so, line and words.
    func render(_ shape: ShapeRecord<Arrow>, in context: RenderContext) {
        let kept = context.shapes.geometry(of: shape.id), detail = kept?.arrowDetail
        let cg = context.cg
        let colors = context.colors(of: shape)
        let width = detail?.width ?? ArrowStyle.strokeWidth, isFaint = detail?.look?.isFaint == true
        // Close up, among many that lead out of the view (`ArrowCrowd`): its line, its ends and its words, each as strong as it is there.
        let fade = context.fade(of: shape.id)
        // Its heads clear of the titles they come down on (`CoveredEnds`); shown through another shape there are none to be under.
        let cleared = context.shownThrough == nil ? cleared(shape, in: context.shapes) : nil
        let body: CGPath, ends: [CGPath]
        cg.saveGState()
        if isFaint { cg.setAlpha(ArrowStyle.faintOpacity) }
        if let drawing = drawing(of: kept, cleared: cleared) {
            // A level arrow, or one with a look: what its kept geometry drew, its body, heads and marks, worked out nothing again.
            let laid = context.isEditing ? editedLabel(of: shape, on: arrowGeometry(of: shape, in: context.shapes), in: context.shapes)
                                         : kept.flatMap(ArrowLabels.laid(from:))
            if let laid { clip(cg, around: laid.frame, reaching: drawing.whole.boundingBoxOfPath, width: width) }
            (body, ends) = (drawing.body, [drawing.heads, drawing.marks])
        } else {
            // As the kept geometry has it: an end of a relationship type is its part of the line through the pill (`EndLine`), worked out once.
            let geometry = cleared ?? arrowGeometry(shape.props, detail: detail, in: context.shapes)
            // The label as the kept geometry has it (asked of Adornments' layout input once, not each frame); while it is edited, as it is edited.
            let laid = context.isEditing ? editedLabel(of: shape, on: arrowGeometry(of: shape, in: context.shapes), in: context.shapes)
                                         : kept.flatMap(ArrowLabels.laid(from:))
            if let laid { clip(cg, around: laid.frame, reaching: geometry.bodyPath.boundingBoxOfPath, width: width) }
            (body, ends) = (geometry.bodyPath, [geometry.arrowheadsPath(strokeWidth: width)])
        }
        cg.setStrokeColor(colors?.solid ?? ArrowStyle.color.cgColor)
        cg.setLineWidth(width)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        let raised = RaisedEnds(of: shape.props, width: width, in: context)
        if fade != nil || raised != nil {
            let opacity = isFaint ? ArrowStyle.faintOpacity : 1
            cg.stroke(body, fading: fade, opacity: opacity)
            // Its heads first, then its marks, which are always square to the card.
            for (index, end) in ends.enumerated() { cg.draw(ends: end, fading: fade, beside: index == 0 ? raised : nil, opacity: opacity) }
        } else {
            cg.addPath(body)
            for end in ends { cg.addPath(end) }
            cg.strokePath()
        }
        cg.restoreGState()
        let laid = context.isEditing ? nil : kept.flatMap(ArrowLabels.laid(from:))
        // The pill that leads the label is Adornments' (drawn over the canvas, where it is clicked): the body is cut around it.
        if let laid, shape.props.hasText {
            cg.saveGState()
            if isFaint || fade != nil { cg.setAlpha((isFaint ? ArrowStyle.faintTextOpacity : 1) * (fade?.strength(at: laid.frame.center) ?? 1)) }
            context.drawMentionText(ArrowLabels.placement(of: shape.props.text, in: laid.text, ink: colors?.ink))
            cg.restoreGState()
        }
    }

    /// Clips to everything around the label's cut: what the body (`body`, its bounds) and its heads and marks reach, less the cut.
    private func clip(_ cg: CGContext, around label: CGRect, reaching body: CGRect, width: CGFloat) {
        let pad = max(width * 4, ArrowMarks.circleCentre + ArrowMarks.circleRadius + width)
        let reach = body.union(label).insetBy(dx: -pad, dy: -pad)
        cg.addRect(reach)
        cg.addPath(ArrowLabels.cut(label))
        cg.clip(using: .evenOdd)
    }

    /// Open: arrows never bind to arrows. Its label is part of it (`label`), and its bounds hold
    /// it, as tldraw's geometry does.
    func geometry(of shape: ShapeRecord<Arrow>, in context: ShapeContext) -> ShapeGeometry {
        // How it is drawn among the connections sharing its path (Connections' `ConnectionBundle`): a bundle's member is drawn by
        // its lead, its outline the lead's (never empty, which would reach everywhere) and hidden: not drawn, hit or spoken.
        let bundle = context.layoutInput(ConnectionBundle.input, of: shape)
        if let lead = bundle?.lead, let led = context.geometry(of: lead), !led.outline.isEmpty {
            return ShapeGeometry(outline: led.outline, bounds: led.bounds, isClosed: false, isHidden: true)
        }
        let (geometry, laidDetail, line, stack) = laidOut(shape, bundle: bundle, in: context)
        var detail = laidDetail
        // A level arrow, or one with a look, keeps what a frame draws (a plain one keeps nothing, and is drawn as ever).
        if detail?.look != nil || geometry.isLevel {
            var kept = detail ?? ArrowDetail(line: nil, look: nil, width: ArrowStyle.strokeWidth)
            kept.drawing = ArrowDrawing(geometry, detail: kept)
            detail = kept
        }
        var bounds = geometry.bodyPath.boundingBoxOfPath
        // Fanned at one end only (rows into one table): its pill slides toward its other end, where the lines are apart (E8 panel 2),
        // unless the person placed it; stacked out from a row its connections part from, at its place in the stack, on its stub.
        // Kept, so its label is edited there too.
        var slid = bundle.flatMap { Self.fannedLabelPosition($0, of: shape.props) }
        // One of several with the same two ends, whose lines run steeply: each label further along than the last.
        if slid == nil, line == nil, (detail?.spread?.slotsReach ?? 0) > 0, let bundle {
            slid = Self.slotLabelPosition(of: shape, bundle: bundle, on: geometry, in: context)
        }
        let length = geometry.bodyLength
        if let along = stack?.along, let end = stack?.end, length > 0 { slid = end == .start ? along / length : 1 - along / length }
        var laid = line == nil ? ArrowLabels.laid(of: shape, on: geometry, in: context, position: slid) : nil
        // Laid along its line where the row's other connections leave too: out along it, clear of their lines.
        if stack?.along == nil, let found = laid, let bundle, let cleared = clearOfParted(found, of: shape, bundle: bundle, on: geometry, from: slid, in: context) {
            (slid, laid) = (cleared.position, cleared.laid)
        }
        detail?.labelPosition = slid
        if let laid { bounds = bounds.union(laid.frame) }
        return ShapeGeometry(outline: [geometry.start, geometry.middle, geometry.end], bounds: bounds, isClosed: false, label: laid?.frame,
                             labelLead: laid?.lead, detail: detail, isHidden: bundle?.lead != nil)
    }

    /// Where a fanned arrow's label goes: toward the end that isn't fanned, as near it as its clearance lets; nil where it's fanned
    /// at both ends or neither, or the person moved its label off halfway.
    static func fannedLabelPosition(_ bundle: ConnectionBundle, of arrow: Arrow) -> CGFloat? {
        slidToward(bundle, of: arrow).map { $0 == .start ? 0 : 1 }
    }

    /// The end a fanned arrow's label slides to: the one that isn't fanned; nil where it's fanned at both ends or neither, or the
    /// person moved its label off halfway.
    static func slidToward(_ bundle: ConnectionBundle, of arrow: Arrow) -> ConnectionBundle.End? {
        guard arrow.labelPosition == ArrowLabelLayout.defaultPosition else { return nil }
        // A loop's pill sits in its first row's band, where every other row's pill sits.
        if bundle.loop != nil { return .start }
        switch (bundle.fan(at: .start) != nil, bundle.fan(at: .end) != nil) {
        case (false, true): return .start
        case (true, false): return .end
        default: return nil
        }
    }

    /// Its label as it is edited, at the size what's typed needs, where the kept geometry lays it (a fanned arrow's slid toward
    /// its other end), so the editor and the body's cut are where the label is drawn (review R22).
    func editedLabel(of shape: ShapeRecord<Arrow>, on geometry: ArrowGeometry, in context: ShapeContext) -> ArrowLabels.Laid? {
        ArrowLabels.laid(of: shape, on: geometry, in: context, editing: true, position: context.geometry(of: shape.id)?.arrowDetail?.labelPosition)
    }

    /// Where its label is, as its geometry has it (kept, so measured once): its text's, and the pill that leads it.
    func labelFrame(of shape: ShapeRecord<Arrow>, in context: ShapeContext) -> CGRect? {
        context.geometry(of: shape.id)?.label
    }

    /// On the body, or anywhere on its label (tldraw's filled label rectangle).
    func hitTest(_ point: CGPoint, on shape: ShapeRecord<Arrow>, in context: ShapeContext) -> Bool {
        // A bundle's member is hit as its lead.
        if context.geometry(of: shape.id)?.isHidden == true { return false }
        let margin = ArrowStyle.hitMargin / context.zoom + ArrowStyle.strokeWidth / 2
        if drawnGeometry(of: shape, in: context).distance(to: point) <= margin { return true }
        return labelFrame(of: shape, in: context)?.contains(point) ?? false
    }

    /// How far `hitTest` reaches past its geometry's bounds: half the stroke and the margin, and the gap at its end, which a head under a
    /// title is brought down into (`CoveredEnds`).
    var hitMargin: HitMargin { HitMargin(world: ArrowGeometry.boundGap + ArrowStyle.strokeWidth / 2, view: ArrowStyle.hitMargin) }

    /// The body and its heads; with a label, the body less the label's cut, and the cut's outline
    /// (tldraw's indicator).
    func indicatorPath(of shape: ShapeRecord<Arrow>, in context: ShapeContext) -> CGPath {
        let line = linePath(of: shape, in: context)
        // A bundle's member is outlined by its lead's outline.
        guard context.geometry(of: shape.id)?.isHidden != true, let label = labelFrame(of: shape, in: context) else { return line }
        let path = CGMutablePath()
        path.addPath(line)
        path.addPath(ArrowLabels.cut(label))
        return path
    }
}

extension ArrowDefinition {
    /// Whether an arrow's end is drawn as its look says (a key's mark), its stored head unused: nothing to toggle there.
    static func isMarked(_ end: ArrowEnd, of id: ShapeID, in context: ShapeContext) -> Bool {
        context.geometry(of: id)?.arrowDetail?.isMarked(end) ?? false
    }
}

extension ArrowDefinition: StrokedShape {
    /// The stroke `render` draws the body and its heads with, whatever the arrow's props: what a
    /// tinted outline of an arrow covers (`Outlines.tinted`), so the line doesn't show along its middle.
    func lineWidth(of shape: ShapeRecord<Arrow>, in context: ShapeContext) -> CGFloat {
        context.geometry(of: shape.id)?.arrowDetail?.width ?? ArrowStyle.strokeWidth
    }

    /// The body and its heads, less the label's cut: what is lit of an arrow that is followed, with nothing round its words. A
    /// bundle's member has none: its lead's is the bundle's.
    func linePath(of shape: ShapeRecord<Arrow>, in context: ShapeContext) -> CGPath {
        let drawn = context.geometry(of: shape.id), path = CGMutablePath()
        if drawn?.isHidden == true { return path }
        let label = labelFrame(of: shape, in: context)
        func add(_ body: CGPath) { path.addPath(label.map { body.cuttingOut(ArrowLabels.cut($0)) } ?? body) }
        // A level arrow's, or one with a look's, as it is kept: its marks are outlined too (as tldraw's indicator holds its heads).
        let cleared = cleared(shape, in: context)
        if let drawing = drawing(of: drawn, cleared: cleared) {
            add(drawing.body)
            path.addPath(drawing.heads)
            path.addPath(drawing.marks)
        } else {
            let geometry = cleared ?? arrowGeometry(of: shape, in: context)
            add(geometry.bodyPath)
            path.addPath(geometry.arrowheadsPath(strokeWidth: ArrowStyle.strokeWidth))
        }
        return path
    }

    /// The body, whole under its words; a bundle's member has none, as its line.
    func bodyPath(of shape: ShapeRecord<Arrow>, in context: ShapeContext) -> CGPath {
        let drawn = context.geometry(of: shape.id)
        if drawn?.isHidden == true { return CGMutablePath() }
        let cleared = cleared(shape, in: context)
        return drawing(of: drawn, cleared: cleared)?.whole ?? (cleared ?? arrowGeometry(of: shape, in: context)).bodyPath
    }

    /// Its heads, or the marks its look puts at its ends.
    func endsPath(of shape: ShapeRecord<Arrow>, in context: ShapeContext) -> CGPath {
        let drawn = context.geometry(of: shape.id), path = CGMutablePath()
        if drawn?.isHidden == true { return path }
        let cleared = cleared(shape, in: context)
        guard let drawing = drawing(of: drawn, cleared: cleared) else {
            return (cleared ?? arrowGeometry(of: shape, in: context)).arrowheadsPath(strokeWidth: ArrowStyle.strokeWidth)
        }
        path.addPath(drawing.heads)
        path.addPath(drawing.marks)
        return path
    }
}

extension ArrowDefinition: BrushHitTesting {
    /// Exact, against the visible body: a brush in the hollow of a bent arrow's bounds doesn't
    /// select it (arrows are open, as in tldraw), nor does one over only the hidden stub inside a
    /// bound shape. A brush that reaches its label selects it too, as tldraw's filled label does.
    func brushHitTest(_ brush: CGRect, on shape: ShapeRecord<Arrow>, in context: ShapeContext) -> Bool {
        if context.geometry(of: shape.id)?.isHidden == true { return false }
        let geometry = drawnGeometry(of: shape, in: context)
        if geometry.crosses(brush.polygon) { return true }
        return labelFrame(of: shape, in: context)?.intersects(brush) ?? false
    }
}

extension ArrowDefinition: HandleProviding {
    /// An end's handle is at its anchor where a dashed line joins it to the arrow (`Connectables.isAimed`, `BindingHintsOverlay`), and
    /// else where the arrow is drawn to end, at its tip or at its start on the card's edge, so that none lies on a shape's words with
    /// nothing to say what it is (a deviation from tldraw). The bend handle hides when it would crowd an end.
    func handles(of shape: ShapeRecord<Arrow>, in context: ShapeContext) -> [HandleLocation<ArrowHandle>] {
        let geometry = drawnGeometry(of: shape, in: context)
        let camera = context.camera
        let middle = camera.toView(geometry.middle)
        // Half of an arc through a relationship type's pill has no bend of its own: the pill is dragged to bend it.
        let line = context.geometry(of: shape.id)?.arrowDetail?.line
        // A half of the line through a relationship type's pill: its end at the pill is where the line meets the pill, not the pill's
        // middle, where the handle would cover the type's name.
        let ends = Dictionary(uniqueKeysWithValues: [ArrowEnd.start, .end].map { end in
            (end, end == line?.hubEnd || isAtTip(end, of: shape, in: context) ? geometry.visiblePoint(at: end) : geometry.handlePoint(at: end))
        })
        var isMiddleClear = line?.bend == nil && ends.values.allSatisfy { camera.toView($0).distance(to: middle) >= ArrowStyle.middleHandleMinDistance }
        // Not over the pill that leads its label, which is Adornments' and is pressed (a deviation from tldraw, only for an arrow
        // with a pill): the handle would sit on its name.
        if isMiddleClear, let lead = context.geometry(of: shape.id)?.labelLead,
           lead.insetBy(dx: -ArrowStyle.leadHandleClearance / camera.zoom, dy: -ArrowStyle.leadHandleClearance / camera.zoom).contains(geometry.middle) {
            isMiddleClear = false
        }
        let visible: [ArrowHandle] = [.terminal(.start), .terminal(.end)] + (isMiddleClear ? [.middle] : [])
        return visible.map { handle in
            if case .terminal(let end) = handle, let point = ends[end] { return HandleLocation(handle, at: point) }
            return HandleLocation(handle, at: geometry.point(for: handle))
        }
    }

    /// Whether an end is bound and aimed at nothing in its shape: its handle is where the arrow is drawn to end.
    private func isAtTip(_ end: ArrowEnd, of shape: ShapeRecord<Arrow>, in context: ShapeContext) -> Bool {
        guard let binding = shape.props[end].binding else { return false }
        return !Connectables(shapes: context).isAimed(binding, fromDot: shape[ChannelProperty.self] != nil)
    }

    /// A double-click on an end toggles its head; on the bend handle, it edits the label, as a
    /// double-click on the arrow does (tldraw's: a handle's double-click that changes nothing edits).
    func pressHandle(_ handle: ArrowHandle, of shape: ShapeRecord<Arrow>, at pointer: Pointer, in editor: CanvasEditor) -> HandlePress {
        if pointer.clickCount == 2, case .terminal(let end) = handle {
            // A marked end has no head to toggle (the look says what it is drawn with): the double-click does nothing there.
            if !ArrowDefinition.isMarked(end, of: shape.id, in: editor.shapeContext) {
                editor.transact("Toggle Arrowhead") { $0.update(shape.id, as: Arrow.self) { $0.props.toggleArrowhead(at: end) } }
            }
            return .consumed
        }
        if pointer.clickCount == 2, handle == .middle {
            // As a double-click on the arrow is (an end of a relationship type opens the card instead of editing words it has none of).
            editor.open(shape.id, at: pointer.world, clickCount: pointer.clickCount)
            return .consumed
        }
        // Pressing a bound end outlines the shape it's bound to.
        if case .terminal(let end) = handle, let binding = shape.props[end].binding {
            editor.hintedShapeID = binding.shapeID
            editor.hintedPart = binding.part
        }
        return .drag
    }

    func dragSession(for handle: ArrowHandle, of shape: ShapeRecord<Arrow>, from origin: CGPoint, in editor: CanvasEditor) -> any Session {
        let targeting = editor.service(ArrowTargeting.self)!
        let arrow = shape.props
        var isPrecise = false
        if case .terminal(let end) = handle, let binding = arrow[end].binding {
            isPrecise = binding.isPrecise
        }
        // From where the handle is drawn (`handles(of:)`): an end at its tip, or a half's at a relationship type's pill, isn't at its anchor.
        var point = targeting.geometry(of: arrow, id: shape.id).point(for: handle)
        var isTip = false
        if case .terminal(let end) = handle {
            isTip = isAtTip(end, of: shape, in: editor.shapeContext)
            if isTip || editor.shapeContext.geometry(of: shape.id)?.arrowDetail?.line?.hubEnd == end {
                point = drawnGeometry(of: shape, in: editor.shapeContext).visiblePoint(at: end)
            }
        }
        let drag = ArrowHandleDragSession(arrowID: shape.id, handle: handle,
                                          handleOffset: point - origin,
                                          isPrecise: isPrecise, targeting: targeting, heldAt: isTip ? origin : nil)
        // A pause at a tip aims nothing, as it isn't inside the shape: its drag starts the pause once it aims.
        if case .terminal(let end) = handle, arrow[end].binding != nil, !isPrecise, !isTip {
            drag.startDragPreciseTimer()
        }
        return drag
    }
}

extension ArrowDefinition: CustomTranslation {
    /// tldraw's arrow onTranslateStart and onTranslate:
    /// - Moving with a shape it's bound to, every binding stays (an end bound to a shape left
    ///   behind stretches) and free ends move by the delta.
    /// - Moving without any of its shapes (alone, or with unrelated shapes), bound ends are made
    ///   precise where they are, committed before the first move. Each end stays bound, its anchor
    ///   sliding with the pointer, while that point is on its shape; off it, the end lets go, and
    ///   it binds again if the point comes back.
    /// Deliberate, pre-existing deviation: the ends probe at the full delta (tldraw: delta × 0.5),
    /// as the POC's transcript pins. And one of this app's: an end bound to a part (a row), or at a shape's own line, stays bound to
    /// it, where it is, however the arrow moves alone, since its side point is on the shape's edge and any move outward would free it.
    func beginTranslation(of shape: ShapeRecord<Arrow>, movingWith moving: Set<ShapeID>,
                          in transaction: inout Transaction) -> ShapeTranslation<Arrow> {
        // Ends bound to a part stay as they are; the rest go by tldraw's rules.
        var ends = [ArrowEnd.start, .end].filter { shape.props[$0].binding?.part == nil }
        var arrow = shape.props
        let movesWithItsShapes = [ArrowEnd.start, .end].contains { end in arrow[end].binding.map { moving.contains($0.shapeID) } ?? false }
        if movesWithItsShapes {
            let start = arrow
            return ShapeTranslation { delta, shape, _ in
                for end in ends {
                    if case .free(let point) = start[end] { shape.props[end] = .free(point + delta) }
                }
            }
        }
        // Alone, an end at a shape's line, or at a shape that is one, stays too. Asked only here: it lays the shape out, which an
        // arrow moved with its shapes (a drag of a whole board) has no need of.
        let connectables = Connectables(shapes: transaction.shapes)
        ends.removeAll { connectables.isMetLevel(shape.props[$0].binding) }
        let detail = transaction.shapes.geometry(of: shape.id)?.arrowDetail
        let geometry = ArrowGeometry(arrow: arrow, strokeWidth: ArrowStyle.strokeWidth, isThrough: detail?.isThrough ?? false,
                                     spread: detail?.spread ?? ArrowSpread()) { connectables[$0] }
        var bindings: [ArrowEnd: ArrowBinding] = [:]
        for end in ends {
            guard var binding = arrow[end].binding, let bounds = connectables[binding.shapeID]?.bounds else { continue }
            binding.normalizedAnchor = normalizedAnchor(geometry.handlePoint(at: end), in: bounds)
            binding.isPrecise = true
            arrow[end] = .bound(binding)
            bindings[end] = binding
        }
        transaction.update(shape.id, as: Arrow.self) { $0.props = arrow }
        let startHandle = geometry.startHandle, endHandle = geometry.endHandle
        // Each end sees only what the plugins' rules let it bind to (tldraw's onTranslate, which
        // looks for the shape under an end through its canBind filter).
        let rules = transaction.shapes.registry.contributions(to: ArrowBindingRules.self).map(\.value)
        let record = transaction.shapes.shape(shape.id), registry = transaction.shapes.registry, shapes = transaction.shapes
        func accepts(_ end: ArrowEnd) -> ((AnyShapeRecord) -> Bool)? {
            guard !rules.isEmpty, let record else { return nil }
            return { candidate in ArrowBindingQuery(arrow: record, end: end, shape: candidate, registry: registry, shapes: shapes).isAllowed(by: rules) }
        }
        let filters = [ArrowEnd.start: accepts(.start), .end: accepts(.end)]
        return ShapeTranslation { delta, shape, shapes in
            let connectables = Connectables(shapes: shapes)
            for (end, handle, binding) in [(ArrowEnd.start, startHandle, bindings[.start]), (.end, endHandle, bindings[.end])]
            where ends.contains(end) {
                let point = handle + delta
                if var binding, let target = connectables.shape(at: point, accepting: filters[end] ?? nil), target.id == binding.shapeID {
                    binding.normalizedAnchor = normalizedAnchor(point, in: target.bounds)
                    shape.props[end] = .bound(binding)
                } else {
                    shape.props[end] = .free(point)
                }
            }
        }
    }
}

extension ArrowDefinition: PaintOrderAnchored {
    /// Just above the highest shape it's bound to, so it's never hidden behind its own shapes; an arrow with an end at a row
    /// (a key, writes, reads, calls) just below the lowest (`paintsBelowAnchor`), however it was made, so a card it passes
    /// covers it and no line strikes through a table's text. Its ends sit at the rows' sides, outside the cards, so its
    /// marks and heads still show, unless a container of one end (a database, a frame) is painted after the lower end: that
    /// container's surface would hide the arrow, its end and its mark, so the arrow is just above the container instead,
    /// still under the cards in it. One that says so (`Arrow.behind`) is behind every card of the board, whatever it's bound
    /// to (`paintsBehind`). Both depart from tldraw, whose new arrows go on top.
    func paintAnchor(of shape: ShapeRecord<Arrow>, in document: CanvasDocument) -> ShapeID? {
        Self.placing(shape.props, in: document)?.shape
    }

    func paintsBelowAnchor(_ shape: ShapeRecord<Arrow>, in document: CanvasDocument) -> Bool {
        Self.placing(shape.props, in: document)?.below ?? false
    }

    func paintsBehind(_ shape: ShapeRecord<Arrow>) -> [ShapeID]? {
        shape.props.behind ? [shape.props.start.binding?.shapeID, shape.props.end.binding?.shapeID].compactMap { $0 } : nil
    }

    /// An arrow with an end at a row follows its ends' containment (just above the container of its higher end); one bound to
    /// shapes as wholes follows none (review R26).
    func paintAnchorFollowsContainment(of shape: ShapeRecord<Arrow>) -> [ShapeID] {
        let arrow = shape.props
        guard arrow.start.binding?.part != nil || arrow.end.binding?.part != nil else { return [] }
        return [arrow.start.binding?.shapeID, arrow.end.binding?.shapeID].compactMap { $0 }
    }

    /// The shape an arrow is painted against, and whether just below it. From the arrow's props and the order and
    /// containment of the document alone.
    private static func placing(_ arrow: Arrow, in document: CanvasDocument) -> (shape: ShapeID, below: Bool)? {
        let ends = [arrow.start, arrow.end].compactMap { terminal in
            terminal.binding.flatMap { binding in document.index(of: binding.shapeID).map { (index: $0, id: binding.shapeID) } }
        }
        guard let lowest = ends.min(by: { $0.index < $1.index }), let highest = ends.max(by: { $0.index < $1.index }) else { return nil }
        guard arrow.start.binding?.part != nil || arrow.end.binding?.part != nil else { return (highest.id, false) }
        // The innermost container of an end painted after the lowest shape (a member is above its container, so only the
        // higher end can have one): the arrow goes just above it.
        var covering: (index: Int, id: ShapeID)?
        var container = document[highest.id]?.container
        var steps = 0
        while let held = container, steps < 64, let index = document.index(of: held) {
            if index > lowest.index, index > (covering?.index ?? -1) { covering = (index, held) }
            container = document[held]?.container
            steps += 1
        }
        if let covering { return (covering.id, false) }
        return (lowest.id, true)
    }
}

extension Arrow {
    /// The arrow with `ends` let go of the shapes they're bound to: each end stays where it
    /// visibly is, and the arrow keeps its curve.
    @MainActor
    func releasing(_ ends: Set<ArrowEnd>, markReach: (start: CGFloat, end: CGFloat) = (0, 0), spread: ArrowSpread = ArrowSpread(),
                   connectables: Connectables) -> Arrow {
        // As it is drawn among others sharing its path, so a line bowed apart from its pair keeps its place when freed.
        let geometry = ArrowGeometry(arrow: self, strokeWidth: ArrowStyle.strokeWidth, markReach: markReach, spread: spread) { connectables[$0] }
        var arrow = self
        if let bend = geometry.bendKeepingCurve(movingHandlesToVisibleEndsAt: ends) {
            arrow.bend = bend
        }
        for end in ends {
            arrow[end] = .free(geometry.visiblePoint(at: end))
        }
        if let body = geometry.levelBody {
            // A level curve can't be kept by a bend of the new arrow (let go at both ends it is an arc or a line; at one, a
            // curve whose free end has no way out), so the arrow keeps the nearest it can: its middle, by length.
            arrow.bend = 0
            let freed = ArrowGeometry(arrow: arrow, strokeWidth: ArrowStyle.strokeWidth) { connectables[$0] }
            arrow.bend = (body.measured().point(atFraction: 0.5) - freed.bendOrigin).dot(freed.bendAxis)
        }
        return arrow
    }
}

extension ArrowDefinition: ShapeReferencing {
    /// An end bound to a shape `map` renames stays bound, to that one: a copy of an arrow is bound
    /// to the copies of its shapes. An end bound to a shape `map` drops lets go of it where it's
    /// drawn, and the arrow keeps its curve: deleting the shape does this (inside the deleting
    /// transaction, while the shape still exists), and so does copying the arrow without it, as
    /// tldraw's copy does. Nil when such a shape isn't in `context`, so where its end is drawn
    /// can't be told.
    func remappingReferences(of shape: ShapeRecord<Arrow>, _ map: (ShapeID) -> ShapeID?, in context: ShapeContext) -> Arrow? {
        let connectables = Connectables(shapes: context)
        var released: Set<ArrowEnd> = []
        var remapped: [ArrowEnd: ShapeID] = [:]
        for end in [ArrowEnd.start, .end] {
            guard let binding = shape.props[end].binding else { continue }
            if let id = map(binding.shapeID) {
                remapped[end] = id
            } else if connectables[binding.shapeID] != nil {
                released.insert(end)
            } else {
                return nil
            }
        }
        var arrow = released.isEmpty ? shape.props : shape.props.releasing(released, markReach: context.geometry(of: shape.id)?.arrowDetail?.markReach ?? (0, 0),
                                                                                 spread: context.geometry(of: shape.id)?.arrowDetail?.spread ?? ArrowSpread(), connectables: connectables)
        for (end, id) in remapped {
            guard var binding = arrow[end].binding else { continue }
            binding.shapeID = id
            arrow[end] = .bound(binding)
        }
        return arrow
    }

    /// The parts its ends are bound to (rows), each with its shape.
    func boundParts(of shape: ShapeRecord<Arrow>) -> [PartAddress] {
        [shape.props.start, shape.props.end].compactMap { terminal in terminal.binding.flatMap { $0.part == nil ? nil : $0.address } }
    }

    /// Each end bound to a part `move` sends elsewhere is bound there: another part (precise and exact, as a part end is,
    /// its stored anchor kept as where it last was), or a shape as a whole (its middle, as a port's drag binds one). Nil
    /// when nothing moved.
    func movingParts(of shape: ShapeRecord<Arrow>, _ move: (PartAddress) -> PartAddress) -> Arrow? {
        var arrow = shape.props
        for end in [ArrowEnd.start, .end] {
            guard var binding = arrow[end].binding, binding.part != nil else { continue }
            let moved = move(binding.address)
            guard moved != binding.address else { continue }
            binding.shapeID = moved.shape
            binding.part = moved.part
            if moved.part == nil {
                binding.normalizedAnchor = CGPoint(x: 0.5, y: 0.5)
                binding.isPrecise = false
                binding.isExact = false
            }
            arrow[end] = .bound(binding)
        }
        return arrow == shape.props ? nil : arrow
    }
}

/// For a selected arrow bound to shapes: a faint dashed stub from each anchor to where the arrow
/// visibly ends, with a dot at an imprecise anchor (the shape's center) or a cross at a precise
/// one, for the ends aimed at a spot (`Connectables.isAimed`); an arrow being drawn is from a dot too.
struct BindingHintsOverlay: CanvasOverlay {
    var space: OverlaySpace { .world }

    func draw(in overlay: OverlayContext) {
        let editor = overlay.editor
        // The arrow being drawn or re-aimed (the selection, but for one drawn for another plugin's
        // gesture, which leaves the selection alone), else the selected one.
        let drag = editor.session as? ArrowHandleDragSession
        guard editor.currentToolID == .select || drag != nil,
              let id = drag?.arrowID ?? editor.selection,
              let record = editor.document[id]?.typed(as: Arrow.self) else { return }
        let arrow = record.props, geometry = ArrowDefinition().drawnGeometry(of: record, in: overlay.shapes)
        let zoom = overlay.zoom
        let lineWidth = ArrowStyle.bindingHintWidth / zoom
        let context = overlay.cg

        context.saveGState()
        context.setAlpha(ArrowStyle.bindingHintOpacity)
        context.setStrokeColor(ArrowStyle.bindingHintColor.cgColor)
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        let isFromDot = drag?.connecting != nil || editor.document[id]?[ChannelProperty.self] != nil
        let connectables = Connectables(shapes: overlay.shapes)
        for end in [ArrowEnd.start, .end] {
            guard let binding = arrow[end].binding, connectables.isAimed(binding, fromDot: isFromDot) else { continue }
            let handle = geometry.handlePoint(at: end)
            let markerRadius = (binding.isPrecise ? ArrowStyle.bindingCrossSize / 2 : ArrowStyle.bindingDotRadius) / zoom

            if let stub = geometry.bindingStub(at: end, inset: markerRadius) {
                context.saveGState()
                // Dashes get too small to read when zoomed far out.
                if zoom >= 0.2 {
                    context.setLineDash(phase: 0, lengths: [2 * lineWidth, 2 * lineWidth])
                }
                context.addPath(stub)
                context.strokePath()
                context.restoreGState()
            }

            if binding.isPrecise {
                // A cross, turned to line up with the arrow's path.
                let direction = geometry.directionFromHandle(at: end)
                let half = ArrowStyle.bindingCrossSize / 2 / zoom
                let a = direction.rotated(around: .zero, by: .pi / 4) * half
                let b = direction.rotated(around: .zero, by: -.pi / 4) * half
                context.move(to: handle - a)
                context.addLine(to: handle + a)
                context.move(to: handle - b)
                context.addLine(to: handle + b)
            } else {
                context.addEllipse(in: CGRect(
                    x: handle.x - markerRadius, y: handle.y - markerRadius,
                    width: markerRadius * 2, height: markerRadius * 2
                ))
            }
            context.strokePath()
        }
        context.restoreGState()
    }
}

public struct ArrowsPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .arrows }
    public func register(into registrar: inout PluginRegistrar) {
        // What an end's drag reads of the keys (`ArrowTargeting`), for the Keyboard Shortcuts window.
        registrar.keyHint("⌥ Drag an Arrow's End", "Bind It Exactly", while: .pointer)
        registrar.keyHint("⌘ or ⌃ Drag an Arrow's End", "Leave It Unbound", while: .pointer)
        registrar.keyHint("⇧ Drag an Arrow's End", "Snap Its Angle", while: .pointer)
        registrar.shape(ArrowDefinition()) { arrow in
            // No tool places one (a port's drag draws it, through `ArrowPortsPlugin`), so it names itself.
            arrow.label("Arrow", systemImage: ArrowStyle.symbol)
            arrow.arrowRow()
            // Its label is mention text, centered on its body: pills, and the slash commands its editor hosts.
            // Its frame is measured by the names its mentions show now: a rename lays it out again.
            arrow.mentionLayout { $0.props.text }
            arrow.mentionText { arrow, shapes in
                guard arrow.props.hasText, let label = shapes.geometry(of: arrow.id).flatMap(ArrowLabels.textFrame(of:)) else { return [] }
                return [ArrowLabels.placement(of: arrow.props.text, in: label)]
            }
            // It may have a color of its own (`ColorsPlugin`): its line, heads and label; with none it is
            // `ArrowStyle.color`, as it was.
            arrow.colorable()
            arrow.checkedByRules()
            // And types: its label says what it is (`/is-a`), where it's drawn, and fits to nothing but
            // itself.
            arrow.typeWords(\.text, drawnIn: { arrow, shapes in
                guard arrow.props.hasText, let label = shapes.geometry(of: arrow.id).flatMap(ArrowLabels.textFrame(of:)) else { return nil }
                return ArrowLabels.placement(of: arrow.props.text, in: label)
            })
            arrow.typeable()
            arrow.relating()                                   // and may be the end of a relationship type
            // An arrow that is an end of a relationship type has no words drawn (`EndLine`): a double-click or Return opens the type's card at
            // the row name it gives, where any other arrow edits its label.
            arrow.opens("Open", where: { shape, editor in editor.relationships?.end(shape.id) != nil }) { shape, editor in
                guard let hub = editor.relationships?.end(shape.id)?.type else { return }
                editor.definitionCards?.open(hub, focus: .endName(shape.id))
            }
            // Its ends, bend and label are parts (⌥Tab), each taking the arrow keys as its drag moves it (`ArrowParts`).
            arrow.shapeParts(named: "ArrowHandles") { editor, shape in ArrowParts.parts(of: shape, in: editor) }
            // VoiceOver: "Arrow, from Checkout to Payment", its label's words its value.
            arrow.accessibility { shape, editor in ArrowParts.accessibility(of: shape, in: editor) }
            // Each head on or off from the Shape menu, as a double-click on its end does (no pointer needed).
            // Left out for an end its look marks (a key's), which has no head to toggle.
            arrow.contextMenu {
                MenuItem(ArrowStyle.toggleStartHead, shownIn: { !ArrowDefinition.isMarked(.start, of: $0, in: $1.shapeContext) }) { $0.toggleArrowhead(at: .start) }
                MenuItem(ArrowStyle.toggleEndHead, shownIn: { !ArrowDefinition.isMarked(.end, of: $0, in: $1.shapeContext) }) { $0.toggleArrowhead(at: .end) }
            }
        }
        registrar.service { ArrowTargeting(editor: $0) }
        registrar.service { ArrowRowNesting(editor: $0) }
        // Drawn for the distance they are seen from.
        registrar.service { ArrowLevels(editor: $0) }
        registrar.mergesShapes { ArrowLevels.merging(in: $0) }
        // A line is a part of what it ends at, as an arrow is of any shape it is bound to.
        registrar.forEveryShape { shapes in
            shapes.shapeParts(named: "lines") { editor, shape in ArrowLevels.parts(of: shape.id, in: editor) }
        }
        registrar.overlay(BindingHintsOverlay())
        // The stretch of a key a card covers, faint over the card (`ArrowUnderCardsOverlay`).
        registrar.overlay(ArrowUnderCardsOverlay())
        // Arrows let go of shapes as they're deleted through `ShapeReferencing`, which the core asks.
    }
}

extension CanvasEditor {
    /// An arrow's resolved geometry, for tests and tools.
    public func arrowGeometry(of id: ShapeID) -> ArrowGeometry? {
        guard let arrow = document[id]?.typed(as: Arrow.self) else { return nil }
        return ArrowDefinition().arrowGeometry(of: arrow, in: shapeContext)
    }

    /// How an arrow looks as its kept geometry has it (its ends' marks, its width: `ConnectionLooks`), nil for one no plugin
    /// gives a look; for tests and what reads an arrow.
    public func arrowLook(of id: ShapeID) -> ConnectionLook? {
        shapeContext.geometry(of: id)?.arrowDetail?.look
    }

    /// Where an arrow's label is, in world units: nil while it says nothing.
    public func arrowLabelFrame(of id: ShapeID) -> CGRect? {
        guard let arrow = document[id]?.typed(as: Arrow.self) else { return nil }
        return ArrowDefinition().labelFrame(of: arrow, in: shapeContext)
    }
}
