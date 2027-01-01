import AppKit
import Geometry
import Palette

extension CanvasEditor {
    /// Draws the whole canvas into `context` (the view's, or an offscreen one). `bounds` is the
    /// view's bounds in view points. Every shape and overlay draws with a fresh graphics state, so
    /// one plugin's leftover alpha or dash can't leak into another's.
    @_spi(Host) public func draw(in context: CGContext, bounds: CGRect, dirtyRect: CGRect) {
        // AppKit drawing (fills, text) goes to the current NSGraphicsContext: make it this one.
        let installsContext = NSGraphicsContext.current?.cgContext !== context
        if installsContext {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        }
        defer { if installsContext { NSGraphicsContext.restoreGraphicsState() } }

        Style.canvasBackground.setFill()
        dirtyRect.fill()
        dotGrid.draw(in: context, bounds: bounds, camera: camera)

        let shapes = shapeContext
        context.saveGState()
        context.scaleBy(x: camera.zoom, y: camera.zoom)
        context.translateBy(x: -camera.origin.x, y: -camera.origin.y)
        let world = camera.toWorld(bounds)
        // Grown so shadows of shapes just offscreen still get drawn, and shapes shaken into view.
        let pad = Style.drawingPad + worldDrawingReach, drawn = world.insetBy(dx: -pad, dy: -pad)
        let offsets = drawingOffsets, registry = registry
        // Previews asked for in earlier frames first, so one finished now is drawn now.
        let previews = boardPreviews, zoom = camera.zoom
        if previews.isPending { previews.build(in: storedFile, until: .now + previews.frameBudget) }
        // Skeletons or not, decided once for the frame; the shape being edited is drawn in full, and so is the stand-in it's
        // edited through.
        let skeletons = drawsSkeletons, editing = editingShapeID, standIn = editingStandIn, customSkeletons = registry.customSkeletons
        // What every shape is drawn with, one drawn in another's place too (`RenderContext.drawShape(inFile:through:standingIn:)`).
        let shownFrame = shownFrame(for: context, skeletons: skeletons), ink = shownFrame.ink, preview = shownFrame.preview(zoom)
        let shown = { [unowned self] (id: ShapeID, transform: CGAffineTransform, standIn: ShapeID) in
            drawShown(id, through: transform, standingIn: standIn, in: context, with: shownFrame)
        }
        // What a plugin leaves out at this camera (`ShapeMerging`), and which shapes are marked, so drawn whatever it says: once for
        // the frame, whatever asks for the shapes in view.
        let merging = merging, hidesOutlines = session?.hidesOutlines == true
        let joined = hidesOutlines && merging == nil ? Outlines() : joinedOutlines
        let leftOut = merging.map { merging in LeftOutShapes(merging: merging, marks: { [unowned self] in MarkedShapes(joined, in: self) }) }
        frameLeftOut = FrameLeftOut(shapes: leftOut)
        defer { frameLeftOut = nil }
        // What plugins have raised off the board (`ShapeRaising`), drawn over it once the rest of it is.
        let raised = RaisedShapes(self), raisedEnds = raised.isEmpty ? [:] : raised.ends(in: self)
        let onBoard = raised.isEmpty ? nil : FramePass(boardWithout: raised.all)
        let (asked, hint) = besideHint(hidesOutlines ? Outlines() : joined)
        // The shapes some plugin outlines in dashes: an open one's stand in for its line, which isn't drawn.
        let dashed = Set(asked.tinted.lazy.filter(\.dashed).flatMap(\.shapes))
        // What plugins paint on shapes (`ShapePaint`), each drawn with its shape.
        let painted = PaintedShapes(self)
        let taking = lifted.isEmpty ? nil : hintedShapeID
        /// A shape as the frame draws it: its skeleton zoomed out (but the one being edited), else its render; and what is painted on it.
        /// `raised`: the context of a part of the frame that is for shapes raised off the board, for the board's when nil.
        func drawShape(_ record: AnyShapeRecord, in shapes: ShapeContext, raised: OverlayContext? = nil) {
            guard let definition = registry.definition(for: record.kind) else { return }
            drawIsolated(context) {
                if !offsets.isEmpty, let offset = offsets[record.id] {
                    context.translateBy(x: offset.x / zoom, y: offset.y / zoom)
                }
                let render = RenderContext(cg: context, shapes: shapes, isEditing: record.id == editing, isEditedThrough: record.id == standIn,
                                           isTaking: record.id == taking,
                                           shapeCount: shownFrame.shapeCount, preview: preview, fileShape: shownFrame.fileShape,
                                           lend: shownFrame.lend, shadows: shapeShadows, skeleton: ink, raisedShapes: raisedEnds, shown: shown)
                let isSkeleton = skeletons && record.id != editing && record.id != standIn
                if dashed.contains(record.id), shapes.geometry(of: record.id)?.isClosed == false {
                    // Its skeleton is the line, and the dashes are it.
                    if isSkeleton { return }
                    clipOutLine(of: record, in: context, shapes: shapes)
                }
                render.drawAsFrameDoes(record, by: definition, skeleton: isSkeleton, customSkeletons: customSkeletons)
            }
            for paint in painted.paints(on: record.id) {
                drawIsolated(context) {
                    if !offsets.isEmpty, let offset = offsets[record.id] { context.translateBy(x: offset.x / zoom, y: offset.y / zoom) }
                    paint.paint(record.id, in: raised ?? overlayContext)
                }
            }
        }
        // A shape painted just below its anchor (a key, under the cards it joins) has a tinted outline (a hover's light) drawn where
        // it is painted, just after it, so the cards above it cover its light as they cover it, and the light never strikes through
        // their words (UX walk 2 structure-4); its own plugin may draw what is covered faint over them.
        var outlines = asked
        outlineMembers.keep(atLeast: outlines.tinted.count + 2)
        let tinted = outlines.tinted.isEmpty ? nil : TintedRings(outlines, hint: hint, members: outlineMembers)
        var beneath: [ShapeID: [TintedOutlines]] = [:]
        // The set read once a frame, never once a lit shape (each ask brings the paint list up to date), and nothing walked on a
        // board with no shape painted below its anchor.
        let belowAnchor = outlines.tinted.isEmpty ? [] : shapeIndex.belowAnchor(in: shapes)
        if !belowAnchor.isEmpty {
            for index in outlines.tinted.indices {
                let group = outlines.tinted[index]
                let under = group.shapes.filter { belowAnchor.contains($0) }
                guard !under.isEmpty else { continue }
                for id in under { beneath[id, default: []].append(group) }
                let lifted = Set(under)
                outlines.tinted[index].shapes.removeAll { lifted.contains($0) }
            }
        }
        let lifted = liftedWhileEdited(in: shapes)
        // The shape edited, painted above what its widening overlaps: a margin round it, as far out as its outline stands and is
        // stroked, is left unpainted by those shapes, so no sliver of what it covers shows between its edge and its ring, and what
        // is under them (a database's surface, the canvas) shows there as it is (UX walk 3 tables-new-1; a fill of the canvas's
        // colour was a grey halo inside a database, review U9-C2). A container is the surface and a shape anchored to another
        // (a key bound to the edited table) is drawn to it, so both are left whole.
        var hole: CGRect?
        if let lifted {
            let margin = (outlineStandoff + Style.indicatorWidth) / zoom
            hole = lifted.frame.insetBy(dx: -margin, dy: -margin)
        }
        let everywhere = drawn.insetBy(dx: -1_000_000, dy: -1_000_000)
        /// A shape as the frame paints it, dimmed or not: clear of the hole round the shape edited, and its light after it when
        /// it is painted below its anchor.
        func paint(_ record: AnyShapeRecord) {
            if let hole, record.id != lifted?.id, !registry.isContainer(record), !(registry.definition(for: record.kind) is any PaintOrderAnchored),
               let frame = shapes.frame(of: record), frame.intersects(hole) {
                context.saveGState()
                context.addRect(everywhere)
                context.addRect(hole)
                context.clip(using: .evenOdd)
                drawShape(record, in: shapes)
                context.restoreGState()
                return
            }
            drawShape(record, in: shapes)
            for group in beneath[record.id] ?? [] {
                strokeOutlines(of: [record.id], rects: [], in: group.color, width: group.width ?? Style.tintedIndicatorWidth,
                               outset: CGFloat(max(group.ring, 0)) * Style.tintedRingPitch, around: drawn,
                               skeletonPixel: skeletons ? ink.pixel : nil, context: context, shapes: shapes, tinted: tinted,
                               dashed: group.dashed, linesAlone: group.linesAlone || group.dashed)
            }
        }
        // The dim waits for the camera to rest (`Style.dimCameraRest`): its layers cost more than a moving frame has, and the
        // frame at rest draws it (asked for once, by the first frame that leaves it out). The rings and the rest of the outlines are as ever.
        let moving = outlines.dim != nil && cameraIsMoving
        dimLeftOut = moving
        if moving { drawDimWhenCameraRests() }
        let dim = moving ? nil : outlines.dim
        // The shapes waiting to be placed (`placeLater`): a context over them alone, so each has its geometry, laid out as shapes of
        // the file where they'd land.
        let pending = pendingShapes
        let pendingContext = pending.isEmpty ? shapes : shapes.layingOut(with: pending).over(CanvasDocument(shapes: pending))
        var overlayContext = OverlayContext(cg: context, editor: self, shapes: shapes, visibleRect: world, drawsSkeletons: skeletons,
                                            tintedRings: tinted, dim: dim, leftOut: leftOut, pendingShapes: pending, pendingContext: pendingContext)
        overlayContext.pass = onBoard
        // What lies on a container's surface (nil: the board's) is painted just after it, so whatever is painted over that container
        // covers it: what plugins draw on the floor, then, over that, what is drawn for several shapes, a stretch at a time, each on
        // the container it runs across, at the opacity given.
        let floors = registry.overlays.filter { $0.space == .floor }
        let drawFloor: ((ShapeID?, CGFloat) -> Void)? = floors.isEmpty && merging == nil ? nil : { [unowned self] container, opacity in
            if !floors.isEmpty {
                var onFloor = overlayContext
                onFloor.floor = container
                for overlay in floors { drawIsolated(context) { overlay.draw(in: onFloor) } }
            }
            if let merging { drawIsolated(context) { merging.draw(over: container, in: overlayContext, opacity: opacity) } }
        }
        if let dim {
            var order: [(record: AnyShapeRecord, extent: CGRect)] = []
            forEachShape(in: drawn) { if onBoard?.draws($0.id) != false { order.append(($0, $1)) } }
            drawDimmed(order, by: dim, pad: pad, within: drawn, in: context, drawFloor: drawFloor) { paint($0) }
        } else {
            drawFloor?(nil, 1)
            for record in overlayContext.paintOrder(in: drawn) {
                paint(record)
                if let drawFloor, registry.isContainer(record) { drawFloor(record.id, 1) }
            }
        }
        /// The outlines of the shapes a part of the frame is for: the board's here, and then each raised one's with it.
        func drawAllOutlines(of pass: FramePass?) {
            drawOutlines(outlines, hint: hint, tinted: tinted, in: context, shapes: shapes, around: drawn, skeletonPixel: skeletons ? ink.pixel : nil, of: pass)
        }
        // The shape typed in isn't raised, so what it asks is kept clear here.
        context.saveGState()
        if let typed = editingShapeID, let front = frontOfSelection(of: typed) { context.clip(outside: front) }
        drawAllOutlines(of: onBoard)
        context.restoreGState()
        // The hinted shape's lit part (`hintedPart`: the row a connection would end on).
        if let hint, let part = hintedPart {
            drawPart(part, of: hint, in: Style.accent, width: Style.hintedPartWidth, fill: Style.hintedPartFillOpacity, context: context, shapes: shapes)
        }
        // The shapes waiting to be placed, faint, over the board's and its outlines, under what overlays draw (which decorate them
        // too).
        if !pending.isEmpty {
            Self.drawingPending(in: context) {
                for record in pending { drawShape(record, in: pendingContext) }
            }
        }
        // A drag's ghosts (`Session.ghosts`), nearly opaque, bare: no overlay decorates them.
        if let ghosts = session?.ghosts, !ghosts.isEmpty {
            let ghostContext = shapes.layingOut(with: ghosts).over(CanvasDocument(shapes: ghosts))
            Self.drawingPending(in: context, opacity: Style.ghostOpacity) {
                for record in ghosts { drawShape(record, in: ghostContext) }
            }
        }
        // A card's (`CanvasCard.ghosts`): laid out over the board with them in it, so a connection let go of is drawn from the shape it
        // starts at.
        if let ghosts = card?.ghosts(), !ghosts.isEmpty {
            var board = document
            for record in ghosts where board[record.id] == nil { board.append(record) }
            let ghostContext = shapes.layingOut(with: ghosts).over(board)
            Self.drawingPending(in: context, opacity: Style.ghostOpacity) {
                for record in ghosts { drawShape(record, in: ghostContext) }
            }
        }
        for overlay in registry.overlays where overlay.space == .world {
            drawIsolated(context) { overlay.draw(in: overlayContext) }
        }
        if let session {
            drawIsolated(context) { session.draw(in: overlayContext) }
        }
        if !raised.isEmpty {
            raised.draw(with: RaisedShapes.Frame(overlayContext: overlayContext, drawShape: { drawShape($0, in: shapes, raised: $1) }, paint: paint, drawFloor: drawFloor,
                                                 drawOutlines: drawAllOutlines(of:)), in: self)
        }
        drawDropTarget(in: context)
        previews.endFrame()
        if previews.isPending, nextPreviewFrame == nil {
            nextPreviewFrame = scheduler.schedule(after: .zero) { [weak self] in
                self?.nextPreviewFrame = nil
                self?.setNeedsDisplay()
            }
        }
        context.restoreGState()

        for overlay in registry.overlays where overlay.space == .view {
            drawIsolated(context) { overlay.draw(in: overlayContext) }
            if !raised.isEmpty { raised.draw(overlay, with: overlayContext) }
        }
        if let hoveringFiles { drawCaption(of: hoveringFiles, in: context, bounds: bounds) }
    }

    /// What a pass into `context`, whose units are the world's, draws every shape with: made once for it.
    func shownFrame(for context: CGContext, skeletons: Bool) -> ShownFrame {
        let file = storedFile, registry = registry, previews = boardPreviews, deviceScale = context.userSpaceToDeviceSpaceTransform
        /// The previews drawn by a shape drawn at `zoom` (its own, or through a stand-in that scales it).
        func previewAt(_ zoom: CGFloat) -> (ShapeID, CGRect, CGFloat, CGContext) -> Bool {
            { (owner: ShapeID, rect: CGRect, maxScale: CGFloat, cg: CGContext) in
                // Too small on screen to show anything (zoomed out, or no room): nothing asked for.
                guard min(rect.width, rect.height) * zoom >= Style.previewSmallestSide else { return false }
                guard let built = previews.preview(of: BoardID(owner: owner), in: file) else { return false }
                return previews.draw(built, in: cg, fitting: rect, maxScale: maxScale)
            }
        }
        return ShownFrame(skeletons: skeletons,
                          ink: SkeletonInk(fill: Style.skeleton.cgColor, text: Style.skeletonText.cgColor,
                                           pixel: 1 / max(hypot(deviceScale.a, deviceScale.b), .leastNormalMagnitude)),
                          shapeCount: { file.children[$0]?.shapes.count ?? 0 }, preview: previewAt,
                          fileShape: { Self.shape($0, inFile: file, registry: registry) }, lend: { [unowned self] in resolveService($0) })
    }

    #if DEBUG
    /// How many tiles the dot grid has made (debug builds): a frame the camera didn't move makes none.
    @_spi(Host) public var gridTilesMade: Int { dotGrid.tilesMade }

    /// How many frames drew the dot grid's copies through the clip of the pixels their dots touch,
    /// and how many without it (debug builds): a bitmap's are clipped, and no other context's.
    @_spi(Host) public var gridFramesClipped: Int { dotGrid.framesClipped }
    @_spi(Host) public var gridFramesUnclipped: Int { dotGrid.framesUnclipped }

    /// Whether the dot grid clips its copies whatever the context is (debug builds): nil, the
    /// default, leaves it to the context; a test that draws a bitmap unclipped sets false.
    @_spi(Host) public var gridClipOverride: Bool? {
        get { dotGrid.clipOverride }
        set { dotGrid.clipOverride = newValue }
    }

    /// How many shapes' shadows were left out because their fills hid them (debug builds):
    /// `RenderContext.fillWithShadow` on a shape holding everything the context draws into.
    @_spi(Host) public var shadowsSkipped: Int { shapeShadows.skipped }

    /// Whether every shape's shadow is drawn, even one its fill hides (debug builds): the control
    /// a test of leaving them out compares against.
    @_spi(Host) public var shadowsAlwaysDrawn: Bool {
        get { shapeShadows.alwaysDrawn }
        set { shapeShadows.alwaysDrawn = newValue }
    }

    /// Whether finding the shapes in a rect (`paintOrder(in:)`) and under a point (`shape(at:where:)`) goes through every
    /// shape's extent instead of the cells that cover them, and outlining a long list of shapes goes through each of the list
    /// instead of the shapes in view (debug builds): the control a test of the grid and the outlines compares against.
    /// The board shown now; another board shown has its own.
    @_spi(Host) public var scansEveryShape: Bool {
        get { shapeIndex.scansEveryExtent }
        set { shapeIndex.scansEveryExtent = newValue }
    }

    /// How many grids over the paint list's extents the board shown has made, and how many times its paint list was
    /// built (debug builds): a commit that adds shapes at the top of the stack makes neither again.
    @_spi(Host) public var spatialGridsMade: Int { shapeIndex.gridsMade }
    @_spi(Host) public var paintListsBuilt: Int { shapeIndex.paintListsBuilt }

    /// How many sets of the shapes in a list outlined have been made (debug builds): one for a list, kept while it is the same.
    @_spi(Host) public var outlineSetsMade: Int { outlineMembers.made }
    /// How many maps of the tinted groups' outermost rings have been made (debug builds): one for the groups, kept while they are the same.
    @_spi(Host) public var tintedRingMapsMade: Int { outlineMembers.ringMapsMade }
    #endif

    // MARK: Drawing a shape away from where it is

    /// Draws a shape `offset` view points away from where it is, until it's set back to zero: for
    /// an animation that moves how a shape looks without changing it (Selection's refusal shake). Its outline
    /// goes with it, and so do the overlays that decorate it (a title's pill, a lock, its handles),
    /// through `OverlayContext.worldDrawingOffset(of:)`. Everything else goes by where it is: hit
    /// testing, arrows bound to it, pictures of the board. A shape that's deleted loses its
    /// offset.
    public func setDrawingOffset(_ offset: CGPoint, for id: ShapeID) {
        let kept: CGPoint? = offset == .zero || document[id] == nil ? nil : offset
        guard drawingOffsets[id] != kept else { return }
        drawingOffsets[id] = kept
        setNeedsDisplay()
    }

    /// How far from where it is the shape is drawn, in view points (`setDrawingOffset`): zero for
    /// most shapes.
    public func drawingOffset(of id: ShapeID) -> CGPoint { drawingOffsets[id] ?? .zero }

    /// The farthest any shape is drawn from where it is, along either axis, in world units: zero
    /// unless a drawing offset is set (`OverlayContext.worldDrawingReach`).
    var worldDrawingReach: CGFloat {
        drawingOffsets.isEmpty ? 0 : drawingOffsets.values.reduce(0) { max($0, abs($1.x), abs($1.y)) } / camera.zoom
    }

    // MARK: Skeletons

    /// Whether the canvas draws shapes as skeletons now (`CustomSkeleton`): the camera's zoom is
    /// under `skeletonZoom` (35%), where their text no longer reads. Every shape but the one being
    /// edited (`drawsSkeleton(of:)`). What overlays and hit testing that mirror what a shape draws
    /// go by (a face on its text, an adornment's label), so what shows and what answers the pointer
    /// agree; `OverlayContext.drawsSkeletons` is the frame's, and services hear it change
    /// (`EditorService.drawsSkeletonsDidChange`). A shape's geometry isn't told it (`ShapeContext`
    /// has no `drawsSkeletons`, and `skeletonZoom` is host API), so hit testing, the marquee,
    /// arrows' ends, snapping and the minimap go by each shape as they always did.
    public var drawsSkeletons: Bool { camera.zoom < skeletonZoom }

    /// Whether the shape draws as a skeleton now: `drawsSkeletons`, unless it's the shape being
    /// edited, which draws in full under its editing view.
    public func drawsSkeleton(of id: ShapeID) -> Bool { drawsSkeletons && id != editingShapeID && id != editingStandIn }

    // MARK: Pictures of the board
    //
    // What a view that shows the board away from the canvas (the minimap) goes by. Such a picture is
    // kept from frame to frame and redrawn only where shapes moved or changed shape: `damage(since:)`
    // says where. It shows where shapes are, not which is on top: the paint order isn't damage.

    /// What the canvas outlines now: every plugin's outlines (none while the session hides them),
    /// with the hint among the shapes; a shape outlined in full isn't among the faint ones too, and
    /// every plugin's tinted groups are kept as they come, in plugin order; the color is the one every
    /// plugin with full outlines names, else none (the accent). A picture of the board marks the same
    /// shapes.
    @_spi(Host) public var outlines: Outlines {
        var (outlines, hint) = outlinesAndHint
        if let hint { outlines.shapes.append(hint) }
        return outlines
    }

    /// The dim the board is under, every plugin's joined (`Outlines.dim`); nil for none. What a plugin that lights something reads to
    /// come from the dim another is letting go of, so the board is never whole between them. Asks every plugin for its outlines, so
    /// read it as something is lit and not while drawing.
    public var boardDim: Dimming? { outlinesAndHint.outlines.dim }

    /// `outlines` less the hint, which is not appended to `shapes`: a selection of every shape would be copied to add it.
    private var outlinesAndHint: (outlines: Outlines, hint: ShapeID?) {
        besideHint(session?.hidesOutlines == true ? Outlines() : joinedOutlines)
    }

    /// Every plugin's outlines, joined, whether or not the session hides them (`isMarked` goes by them either way).
    var joinedOutlines: Outlines {
        var outlines = Outlines()
        // The color the full outlines are named in, while every plugin with some names the same.
        var named: NSColor??
        for source in registry.outlineSources {
            let more = askingMarks { source(self) }
            if !more.shapes.isEmpty || !more.rects.isEmpty {
                if let first = named { if first != more.color { named = .some(nil) } } else { named = .some(more.color) }
            }
            // The first list of shapes is taken as it is, not copied (⌘A's is every shape).
            if outlines.shapes.isEmpty { outlines.shapes = more.shapes } else if !more.shapes.isEmpty { outlines.shapes += more.shapes }
            if !more.faintShapes.isEmpty { outlines.faintShapes += more.faintShapes }
            if !more.faintMerged.isEmpty { outlines.faintMerged += more.faintMerged }
            if !more.rects.isEmpty { outlines.rects += more.rects }
            if !more.tinted.isEmpty { outlines.tinted += more.tinted }
            if more.outlinesSubject { outlines.outlinesSubject = true }
            // The first plugin's dim is taken as it is (a long one isn't copied); another's is joined to it.
            if let dim = more.dim { outlines.dim = outlines.dim.map { $0.joined(with: dim) } ?? dim }
            if !more.undimmed.isEmpty { outlines.undimmed += more.undimmed }
        }
        for id in outlines.undimmed { outlines.dim?.focus[id] = 1 }
        outlines.color = named ?? nil
        return outlines
    }

    /// Outlines and the hint to draw with them: a shape outlined in full, or the hint, isn't among the faint ones too.
    private func besideHint(_ outlines: Outlines) -> (outlines: Outlines, hint: ShapeID?) {
        var outlines = outlines
        let hint = hintedShapeID
        if !outlines.faintShapes.isEmpty, !outlines.shapes.isEmpty || hint != nil {
            outlines.faintShapes = Self.faint(outlines.faintShapes, leavingOut: outlines.shapes, and: hint)
        }
        return (outlines, hint)
    }

    /// A lit part of a shape (a row), from its kept geometry: all of it, a little inside, rounded, stroked in `color` (`width` in
    /// view points) and filled with `fill` of it, where the shape is drawn. Nothing for a part the geometry doesn't list, or one it
    /// shows none of.
    private func drawPart(_ part: PartID, of id: ShapeID, in color: NSColor, width: CGFloat, fill: CGFloat, context: CGContext, shapes: ShapeContext) {
        guard let frame = shapes.geometry(of: id)?.parts.frame(part), frame.isShown else { return }
        let zoom = camera.zoom, offset = drawingOffset(of: id)
        let inset = Style.hintedPartInset / zoom, radius = Style.hintedPartRadius / zoom
        let rect = frame.whole.offsetBy(dx: offset.x / zoom, dy: offset.y / zoom).insetBy(dx: inset, dy: inset)
        guard rect.width > 0, rect.height > 0 else { return }
        let path = CGPath(roundedRect: rect, cornerWidth: min(radius, rect.width / 2), cornerHeight: min(radius, rect.height / 2), transform: nil)
        context.saveGState()
        context.addPath(path)
        let ink = color.cgColor
        context.setFillColor(ink.copy(alpha: ink.alpha * fill) ?? ink)
        context.fillPath()
        context.addPath(path)
        context.setStrokeColor(ink)
        context.setLineWidth(width / zoom)
        context.strokePath()
        context.restoreGState()
    }

    /// The faint outlines less those outlined in full (and the hint, which is), with no set of all of those (⌘A's is every
    /// shape): each of a few (a hover) is looked for among them, which compares ids, cheaper than
    /// hashing them; more, in one pass over them.
    private static func faint(_ faint: [ShapeID], leavingOut full: [ShapeID], and hint: ShapeID?) -> [ShapeID] {
        guard faint.count > 8 else { return faint.filter { $0 != hint && !full.contains($0) } }
        var unfound = Set(faint)
        let count = unfound.count
        if let hint { unfound.remove(hint) }
        for id in full {
            unfound.remove(id)
            if unfound.isEmpty { return [] }
        }
        return unfound.count == count ? faint : faint.filter(unfound.contains)
    }

    /// Whether any shape's geometry, as the editor keeps it, was worked out from the camera (its kind's geometry read the
    /// camera or the zoom): if none was, a pan or a zoom changes no shape's geometry, so what a plugin keeps that is worked
    /// out from geometries (the selection's bounds) is still right after one.
    public var geometriesReadCamera: Bool { shapeIndex.readsCamera }

    /// The bounds of every shape on the board, in world units: what a picture of all of it shows.
    /// Shapes that could be anywhere (no outline, and no box) and shapes kept aside don't count;
    /// null with none. Kept as shapes change, so asking costs what changed.
    public var shapeBounds: CGRect { shapeIndex.bounds(in: shapeContext) }

    /// All there is on the board shown, in world units: its shapes (`shapeBounds`) and what plugins draw on its floor beside them
    /// (`registrar.boardArea`: a day's hours); null for a board with neither. What fits a board in view goes by it.
    public var boardBounds: CGRect { shapeBounds.union(boardArea(of: board)) }

    /// What plugins draw on a board's floor beside its shapes, null for nothing: what places a shape with nowhere to be keeps off it.
    public func boardArea(of board: BoardID) -> CGRect {
        registry.contributions(to: CorePoints.BoardAreas.self).reduce(.null) { area, entry in entry.value(board, self).map(area.union) ?? area }
    }

    /// Now, for `damage(since:)`: a picture brought up to date keeps it. It's the shown board's: a
    /// picture of another board (kept for when it's shown again) goes by `isCurrent`.
    @_spi(Host) public var damageMark: DamageMark { shapeIndex.mark(in: shapeContext) }

    /// Whether a mark was taken on what the editor keeps of the board shown now: a picture of this
    /// board kept while another was shown is up to date as of it (and `damage(since:)` says what
    /// changed since). False for a mark from another board, or from this board before the editor
    /// last worked it out afresh (it wasn't kept warm, or the file was replaced).
    @_spi(Host) public func isCurrent(_ mark: DamageMark) -> Bool { shapeIndex.isCurrent(mark) }

    /// Where shapes may be other than they were at `mark`, in world units: every shape a commit
    /// since then changed, added or removed, where it was and where it is, with every shape whose
    /// geometry follows one of them (an arrow, its ends' shapes) or the camera. A picture drawn at
    /// `mark` is up to date once it draws there again, grown by however far past its shapes it draws.
    /// Not the paint order: a restack names the shapes it moved in the stack, but not one it carried
    /// along above its anchor. Null when nothing moved; infinite when the editor no longer knows (too
    /// long ago, or a mark that isn't current), or a shape that could be anywhere changed.
    @_spi(Host) public func damage(since mark: DamageMark) -> CGRect { shapeIndex.damage(since: mark, in: shapeContext) }

    /// Draws as shapes waiting to be placed are drawn: at `Style.pendingOpacity` (a drag's ghosts at their own), as one
    /// layer, so what overlaps within it (a shape and its shadow) isn't darkened twice.
    static func drawingPending(in context: CGContext, opacity: CGFloat = Style.pendingOpacity, _ draw: () -> Void) {
        context.saveGState()
        context.setAlpha(opacity)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        draw()
        context.endTransparencyLayer()
        context.restoreGState()
    }

    /// Clips out the line of an open shape of a kind drawn as one (`StrokedShape`), as wide as a tinted outline covers it: what the
    /// shape draws besides (an arrow's words) is drawn, and the line is left to the dashes that stand in for it.
    private func clipOutLine(of record: AnyShapeRecord, in context: CGContext, shapes: ShapeContext) {
        guard let stroked = registry.strokedShapes[record.kind], let width = stroked.erasedLineWidth(of: record, in: shapes),
              let path = stroked.erasedLinePath(of: record, in: shapes) else { return }
        let line = path.copy(strokingWithWidth: width + Style.tintedCoverPad / camera.zoom, lineCap: .round, lineJoin: .round, miterLimit: 10).normalized(using: .winding)
        context.addRect(context.boundingBoxOfClipPath)
        context.addPath(line)
        context.clip(using: .evenOdd)
    }

    /// The shapes in view, in paint order, each with its kept extent, drawn with the board dimmed but for the dim's shapes (`Dimming`).
    /// First every shape that holds shapes on this board (a frame), in paint order, each at its own opacity (a kept one at its
    /// strength, one kept in full as it is, any other at the dimmed opacity, or nearer its own while the dim comes or goes:
    /// `Dimming.rest`), so a lit frame inside a dimmed one stays over it and what a frame holds is drawn over it; then the rest that
    /// isn't kept in one layer at the dimmed opacity, the kept shapes under full in ten bands of strength (a layer each, faintest
    /// first), and the kept shapes at full last. What lies on the containers (`drawFloor`) is over them all, what is drawn for several
    /// shapes as quiet as the rest and what plugins draw there as it is. Each shape is drawn once, looked up in the dim once, and each layer is clipped to
    /// where its shapes are (`pad` more, for a shadow or a shape shaken aside) within `area`, so a layer costs what it holds rather
    /// than the view.
    private func drawDimmed(_ order: [(record: AnyShapeRecord, extent: CGRect)], by dim: Dimming, pad: CGFloat, within area: CGRect,
                            in context: CGContext, drawFloor: ((ShapeID?, CGFloat) -> Void)?, draw: (AnyShapeRecord) -> Void) {
        typealias Entry = (record: AnyShapeRecord, extent: CGRect)
        let floor = NSAppearance.currentDrawing().isDark ? Style.dimmedOpacityDark : Style.dimmedOpacityLight
        let steps = Style.dimBands, rest = dim.restOpacity(floor: floor)
        func alpha(of strength: CGFloat) -> CGFloat? { Dimming.opacity(ofStrength: strength, floor: floor) }
        var containers: [(entry: Entry, alpha: CGFloat?)] = [], unkept: [Entry] = [], full: [Entry] = []
        var bands = [[Entry]](repeating: [], count: steps)
        for entry in order {
            let kept = dim.focus[entry.record.id]
            if registry.isContainer(entry.record) {
                containers.append((entry, kept.map { alpha(of: $0) } ?? rest))
            } else if let kept {
                let strength = kept.isFinite ? min(max(kept, 0), 1) : 0
                if strength >= Style.dimFullStrength { full.append(entry) } else { bands[min(steps - 1, Int(strength * CGFloat(steps)))].append(entry) }
            } else {
                unkept.append(entry)
            }
        }
        /// The shapes drawn as one layer at `alpha`, so what overlaps within it (a shape and its shadow) isn't dimmed twice, and
        /// the layer is only as big as the shapes are.
        func layer(_ alpha: CGFloat, _ shapes: ArraySlice<Entry>) {
            var extent = CGRect.null
            for entry in shapes { extent = extent.union(entry.extent) }
            let clip = extent.isNull || extent.isInfinite || !extent.origin.x.isFinite || !extent.origin.y.isFinite || !extent.width.isFinite || !extent.height.isFinite ? area : extent.insetBy(dx: -pad, dy: -pad).intersection(area)
            guard !clip.isNull, !clip.isEmpty else { return }
            context.saveGState()
            context.clip(to: clip)
            context.setAlpha(alpha)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            for entry in shapes { draw(entry.record) }
            context.endTransparencyLayer()
            context.restoreGState()
        }
        // Frames, in paint order, consecutive ones of one opacity in one layer.
        var start = 0
        while start < containers.count {
            let alpha = containers[start].alpha
            var end = start + 1
            while end < containers.count, containers[end].alpha == alpha { end += 1 }
            if let alpha { layer(alpha, containers[start..<end].map(\.entry)[...]) } else { for index in start..<end { draw(containers[index].entry.record) } }
            start = end
        }
        if let drawFloor { for container in [nil] + containers.map({ Optional($0.entry.record.id) }) { drawFloor(container, rest) } }
        if !unkept.isEmpty { layer(rest, unkept[...]) }
        for band in bands.indices where !bands[band].isEmpty {
            layer(floor + (1 - floor) * (CGFloat(band) + 0.5) / CGFloat(steps), bands[band][...])
        }
        for entry in full { draw(entry.record) }
    }

    /// What dropping the files hovering would do, by the pointer: below and past it, kept inside `bounds`.
    private func drawCaption(of hovering: HoveringFiles, in context: CGContext, bounds: CGRect) {
        let text = NSAttributedString(string: hovering.drop.caption,
                                      attributes: [.font: Style.captionFont, .foregroundColor: NSColor.labelColor])
        let words = text.size(), pad = Style.captionPadding
        let size = CGSize(width: ceil(words.width) + pad.width * 2, height: ceil(words.height) + pad.height * 2)
        let origin = CGPoint(x: max(bounds.minX, min(hovering.location.x + Style.captionOffset.x, bounds.maxX - size.width)),
                             y: max(bounds.minY, min(hovering.location.y + Style.captionOffset.y, bounds.maxY - size.height)))
        drawIsolated(context) {
            let plate = NSBezierPath(roundedRect: CGRect(origin: origin, size: size), xRadius: Style.captionRadius, yRadius: Style.captionRadius)
            NSColor.windowBackgroundColor.setFill()
            plate.fill()
            NSColor.separatorColor.setStroke()
            plate.stroke()
            text.draw(at: CGPoint(x: origin.x + pad.width, y: origin.y + pad.height))
        }
    }

    /// A fresh graphics state and an empty path (the current path isn't part of the graphics
    /// state), so nothing one plugin leaves behind reaches the next.
    private func drawIsolated(_ context: CGContext, _ draw: () -> Void) {
        context.saveGState()
        context.beginPath()
        draw()
        context.beginPath()
        context.restoreGState()
    }

    /// The light on the shape that would take what's dragged, over everything on the board: what's dragged lies over it, and
    /// says nothing of where it goes.
    private func drawDropTarget(in context: CGContext) {
        guard let id = dropTargetID, let record = document[id], let outline = outlinePath(of: record) else { return }
        context.saveGState()
        context.addPath(outline)
        context.setFillColor(Style.accent.withAlphaComponent(Style.dropTargetFillOpacity).cgColor)
        context.fillPath()
        context.addPath(outline)
        context.setStrokeColor(Style.accent.cgColor)
        context.setLineWidth(Style.dropTargetWidth / camera.zoom)
        context.setLineJoin(.round)
        context.strokePath()
        context.restoreGState()
    }

    /// Every plugin's outlines (unless the session hides them), then the hint, in one pass at a
    /// constant screen width; under them, in a wider, lighter pass of their own, the faint ones, and
    /// under those the tinted groups, one pass each in its color, in the order they came: a group's
    /// ring stands off a line and a gap (`Style.tintedIndicatorWidth`, `tintedRingGap`) further out
    /// for each ring it's past the first, so a shape in two groups shows both, and a shape outlined
    /// in full too has its tint one ring further out, clear of the selection's line, and the rows a
    /// group lights are drawn inside their shapes (`TintedOutlines.parts`), where those are drawn in
    /// full. The faint ones are the shape the groups are about, and are stronger beside them, unless a
    /// group outlines that (`Outlines.outlinesSubject`).
    /// Only what meets `area` (world units, what the shapes were drawn for, and in full grown by what
    /// an outline stands off by) is asked for its path and stroked: a shape outlined out of view costs
    /// nothing, however it's outlined, when many shapes are and few are in view (`strokeOutlines`), else a
    /// look at its kept extent. `skeletonPixel` is how big a pixel is (world units)
    /// while shapes are drawn as skeletons, nil while they aren't. `pass` is which of them the part of the frame under way is for, nil for all.
    private func drawOutlines(_ outlines: Outlines, hint: ShapeID?, tinted: TintedRings?, in context: CGContext, shapes: ShapeContext,
                              around area: CGRect, skeletonPixel: CGFloat?, of pass: FramePass?) {
        for group in outlines.tinted {
            let outset = CGFloat(max(group.ring, 0)) * Style.tintedRingPitch
            strokeOutlines(of: group.shapes, rects: [], in: group.color, width: group.width ?? Style.tintedIndicatorWidth, outset: outset, around: area,
                           skeletonPixel: skeletonPixel, context: context, shapes: shapes, tinted: tinted, dashed: group.dashed,
                           linesAlone: group.linesAlone || group.dashed, of: pass)
            drawParts(group.parts, in: group.color, around: area, context: context, shapes: shapes, of: pass)
        }
        let faint = outlines.tinted.isEmpty || outlines.outlinesSubject ? Style.faintIndicatorOpacity : Style.tintedFaintIndicatorOpacity
        strokeOutlines(of: outlines.faintShapes, rects: [], merged: outlines.faintMerged, in: Style.accent.withAlphaComponent(faint),
                       width: Style.faintIndicatorWidth, around: area, skeletonPixel: skeletonPixel, context: context, shapes: shapes, of: pass)
        strokeOutlines(of: outlines.shapes, plus: hint, rects: outlines.rects, in: outlines.color ?? Style.accent, width: Style.indicatorWidth,
                       around: area, skeletonPixel: skeletonPixel, context: context, shapes: shapes, of: pass)
    }

    /// The rows a tinted group lights, of the shapes in view that are drawn in full: a few are each looked up, and of many those of
    /// the shapes in view, as `strokeOutlines` goes about the shapes themselves.
    private func drawParts(_ parts: [PartAddress], in color: NSColor, around area: CGRect, context: CGContext, shapes: ShapeContext, of pass: FramePass?) {
        func draw(_ row: PartID, of shape: ShapeID) {
            if let pass, !pass.outlines(shape) { return }
            drawPart(row, of: shape, in: color, width: Style.tintedPartWidth, fill: Style.tintedPartFillOpacity, context: context, shapes: shapes)
        }
        guard parts.count > Self.outlinesLookedUp, !shapeIndex.scansEveryExtent else {
            for part in parts where !drawsSkeleton(of: part.shape) && shapeIndex.extent(of: part.shape, in: shapes)?.touches(area) == true {
                if let row = part.part { draw(row, of: part.shape) }
            }
            return
        }
        let rows = outlineMembers.rows(of: parts), list = shapeIndex.paintList(in: shapes), all = shapes.storedDocument.shapes
        for position in shapeIndex.positions(touching: area, in: shapes) {
            let id = all[list.order[position]].id
            guard let lit = rows[id], !drawsSkeleton(of: id) else { continue }
            for row in lit { draw(row, of: id) }
        }
    }

    /// How many shapes a list may have to be looked up one by one whatever is in view.
    private static let outlinesLookedUp = 32

    /// `width` and `outset` are in view points; `outset` is how much further out than the others a
    /// tinted ring stands (zero for every other outline): a closed shape's outline, drawn in full,
    /// stands off its edge by the standoff and the outset, and zoomed out its ring on the frame is
    /// grown by the outset; an open shape's is on its own path whatever the outset. A shape drawn
    /// away from where it is has its outline there too.
    ///
    /// `tinted` is given for a tinted group's pass, and says two things that are the groups' alone.
    /// A shape that's outlined in full too stands one ring further out, clear of the selection's
    /// line, which lies over most of ring 0 (looked up only for the shapes that meet `area`, a few
    /// outlined in full compared one by one, many through one set). And an open shape of a kind
    /// drawn as a line (`StrokedShape`), in full, is covered: stroked as wide as its line is on
    /// screen and `Style.tintedCoverPad` more, round, never narrower than `width`, so its own line
    /// and its heads don't show along the middle of the outline; zoomed out, where its skeleton is
    /// a line a view point wide, it's the outline's own width. With `linesAlone` it's the line by itself
    /// that is stroked (`StrokedShape.linePath`), without what else the shape's outline has.
    ///
    /// Drawn in full, a closed shape's outline stands off its edge, `outlineStandoff` view points
    /// (`Style.outlineStandoff`) all the way round, the same for every kind: its kind's
    /// `indicatorPath` grown outward (`addOutline`: a rect and a rounded rect, which every box kind's
    /// is, are built grown directly, corners concentric, so a shape costs what it did; any other
    /// closed outline is grown by path arithmetic), and the box around several shapes (`rects`) the
    /// same, so it holds the shapes' own. An open shape's (an arrow's) is stroked on its own path,
    /// as it has no inside to stand off from, and a closed shape's is on its edge with a standoff
    /// of zero, as the proof of concept drew it.
    ///
    /// Drawn as a skeleton, a shape's outline is its skeleton's rather than its `indicatorPath`: its
    /// kind's own (`CustomSkeletonOutline`), else its kept geometry's, as the default skeleton fills
    /// it, and a shape only a few pixels across is outlined by its bounds (a line from its first
    /// point to its last, if it's open), as its default skeleton is drawn; the shape being edited,
    /// drawn in full, keeps its own. ⌘A zoomed out outlines every shape in view, and stroking a
    /// path costs far more than filling one, so there a rect (most shapes' geometry, and a plugin's
    /// rects) isn't stroked but filled as a ring, the rect grown by half the line less the rect
    /// shrunk by as much: what the stroke paints, but that its corners are square. Nothing here
    /// makes an array per shape.
    ///
    /// `merged`, what is drawn for several shapes (`ShapeMerging`), is covered along its path as an open shape's tint covers it, as wide
    /// as it is drawn and `Style.tintedCoverPad` more.
    ///
    /// `extra` is one shape more than `ids` has (the hint). A few shapes, or a list most of whose shapes are in
    /// view, are each looked up for their kept extent; a longer list with few in view (⌘A on a board of thousands)
    /// costs the shapes in view, each asked whether it is in the list (`outlineMembers`, a set kept while the list is the
    /// same), so a shape out of view costs nothing, selected or not.
    private func strokeOutlines(of ids: [ShapeID], plus extra: ShapeID? = nil, rects: [CGRect], merged: [MergedShapes] = [], in color: NSColor, width: CGFloat,
                                outset: CGFloat = 0, around area: CGRect, skeletonPixel: CGFloat?, context: CGContext, shapes: ShapeContext,
                                tinted: TintedRings? = nil, dashed: Bool = false, linesAlone: Bool = false, of pass: FramePass? = nil) {
        guard !ids.isEmpty || extra != nil || !rects.isEmpty || !merged.isEmpty else { return }
        var ids = ids, extra = extra, rects = rects, merged = merged
        // While some shapes are raised off the board, those the part of the frame under way is for; what is no shape's is the board's.
        if let pass, let only = pass.only {
            let members = ids.count > Self.outlinesLookedUp ? outlineMembers.members(of: ids) : Set(ids)
            ids = only.lazy.map(\.id).filter { members.contains($0) }
            extra = extra.flatMap { pass.outlines($0) ? $0 : nil }
            (rects, merged) = ([], [])
            guard !ids.isEmpty || extra != nil else { return }
        }
        let zoom = camera.zoom, line = width / zoom
        // How far a ring stands out past the others', in world units: its ring on a skeleton's frame
        // is grown by it, and it's part of what a closed shape's outline drawn in full stands off its
        // edge by, which the area reaches too, but not zoomed out, where only a ring's outset stands
        // off (but the shape being edited, drawn in full, keeps its own). A shape outlined in full
        // too is one ring further out than that.
        let away = outset / zoom
        let gap = outlineStandoff / zoom + away
        let lifts = tinted?.hasOutlinedInFull == true
        let liftedAway = away + Style.tintedRingPitch / zoom, liftedGap = gap + Style.tintedRingPitch / zoom
        let reach = line + (skeletonPixel == nil ? (lifts ? liftedGap : gap) : (lifts ? liftedAway : away))
        let area = area.insetBy(dx: -reach, dy: -reach)
        let skeletonOutlines = registry.skeletonOutlines, editing = editingShapeID, standIn = editingStandIn
        let strokedShapes = tinted == nil || dashed ? [:] : registry.strokedShapes
        // Closed shapes' outlines share one path (`strokes`) and one fill (`rings`); open shapes' lines, and what covers a line
        // drawn as wide as its kind says (for each width), each have a path of their own (`LinePaths`).
        let strokes = CGMutablePath(), rings = CGMutablePath()
        let lines = LinePaths()
        var covers: [CGFloat: LinePaths] = [:]
        /// Adds the outline of a shape whose extent meets the area.
        func outline(_ id: ShapeID, _ entry: ShapeIndex.Entry) {
            if let pass, !pass.outlines(id) { return }
            let offset = drawingOffsets[id].map { CGPoint(x: $0.x / zoom, y: $0.y / zoom) } ?? .zero
            let shift = CGAffineTransform(translationX: offset.x, y: offset.y)
            let lifted = lifts && tinted?.isOutlinedInFull(id) == true
            let shapeAway = lifted ? liftedAway : away, shapeGap = lifted ? liftedGap : gap
            if let pixel = skeletonPixel, id != editing, id != standIn {
                let geometry = entry.geometry.flatMap { $0.outline.isEmpty ? nil : $0 }
                let bounds = geometry.map { $0.bounds.offsetBy(dx: offset.x, dy: offset.y) }
                if let geometry, let bounds, Silhouettes.form(of: geometry.bounds, pixel: pixel) != .outline {
                    if geometry.isClosed {
                        Self.addRing(around: bounds.insetBy(dx: -shapeAway, dy: -shapeAway), line: line, dashed: dashed, rings: rings, strokes: strokes)
                    } else {
                        let path = lines.next()
                        path.move(to: geometry.outline[0], transform: shift)
                        path.addLine(to: geometry.outline[geometry.outline.count - 1], transform: shift)
                    }
                    return
                }
                if !skeletonOutlines.isEmpty, let record = shapes.storedDocument[id],
                   let own = skeletonOutlines[record.kind]?.erasedSkeletonIndicatorPath(of: record, in: shapes) {
                    (geometry?.isClosed == false ? lines.next() : strokes).addPath(own, transform: shift)
                    return
                }
                if let geometry, let bounds {
                    // A ring past the first is on the frame, grown, whatever the outline: there's no
                    // growing an outline that isn't a rect, which costs far more than a ring.
                    if geometry.isClosed, shapeAway > 0 || Self.isRect(geometry.outline, bounds: geometry.bounds) {
                        Self.addRing(around: bounds.insetBy(dx: -shapeAway, dy: -shapeAway), line: line, dashed: dashed, rings: rings, strokes: strokes)
                    } else {
                        let path = geometry.isClosed ? strokes : lines.next()
                        path.addLines(between: geometry.outline, transform: shift)
                        if geometry.isClosed { path.closeSubpath() }
                    }
                    return
                }
            }
            if let record = shapes.storedDocument[id],
               let indicator = (linesAlone && entry.geometry?.isClosed == false ? registry.strokedShapes[record.kind]?.erasedLinePath(of: record, in: shapes) : nil)
                ?? registry.definition(for: record.kind)?.erasedIndicatorPath(of: record, in: shapes) {
                if !strokedShapes.isEmpty, entry.geometry?.isClosed == false,
                   let lineWidth = strokedShapes[record.kind]?.erasedLineWidth(of: record, in: shapes) {
                    let coverWidth = max(line, lineWidth + Style.tintedCoverPad / zoom)
                    let own = covers[coverWidth] ?? LinePaths()
                    own.next().addPath(indicator, transform: shift)
                    covers[coverWidth] = own
                } else {
                    addOutline(of: indicator, geometry: entry.geometry, standingOff: shapeGap,
                               to: entry.geometry?.isClosed == false ? lines.next() : strokes, transform: shift)
                }
            }
        }
        // Few shapes, or most of a long list in view: each looked up for its extent. A long list with few in view: the shapes
        // in view, each asked whether it is in the list.
        var inView: [Int]?
        if ids.count > Self.outlinesLookedUp, !shapeIndex.scansEveryExtent {
            let found = shapeIndex.positions(touching: area, in: shapes)
            if found.count * 2 < ids.count { inView = found }
        }
        if let inView {
            let members = outlineMembers.members(of: ids)
            let list = shapeIndex.paintList(in: shapes), all = shapes.storedDocument.shapes
            for position in inView {
                let id = all[list.order[position]].id
                guard members.contains(id) || id == extra, let entry = shapeIndex.entry(for: id, in: shapes) else { continue }
                outline(id, entry)
            }
        } else {
            for id in ids {
                guard shapeIndex.extent(of: id, in: shapes)?.touches(area) == true, let entry = shapeIndex.entry(for: id, in: shapes) else { continue }
                outline(id, entry)
            }
            if let extra, shapeIndex.extent(of: extra, in: shapes)?.touches(area) == true, let entry = shapeIndex.entry(for: extra, in: shapes) {
                outline(extra, entry)
            }
        }
        for rect in rects where rect.touches(area) {
            if skeletonPixel != nil {
                Self.addRing(around: rect, line: line, dashed: dashed, rings: rings, strokes: strokes)
            } else if gap > 0 {
                strokes.addRoundedRect(in: rect.insetBy(dx: -gap, dy: -gap), cornerWidth: gap, cornerHeight: gap)
            } else {
                strokes.addRect(rect)
            }
        }
        for line in merged where line.path.boundingBox.touches(area) {
            let coverWidth = max(width, line.width + Style.tintedCoverPad) / zoom, own = covers[coverWidth] ?? LinePaths()
            own.next().addPath(line.path)
            covers[coverWidth] = own
        }
        guard !strokes.isEmpty || !rings.isEmpty || !lines.isEmpty || !covers.isEmpty else { return }
        context.saveGState()
        // A translucent color painted twice where a ring, a stroke and a cover meet would be darker
        // there: painted opaque into a layer, which takes the color's alpha as a whole.
        var ink = color.cgColor
        let pathCount = (rings.isEmpty ? 0 : 1) + (strokes.isEmpty ? 0 : 1) + lines.paths.count + covers.values.reduce(0) { $0 + $1.paths.count }
        let dashes = dashed ? DashedStroke.pieces(of: [strokes], closed: true, on: Style.dashOn / zoom, off: Style.dashOff / zoom)
            + DashedStroke.pieces(of: lines.paths, closed: false, on: Style.dashOn / zoom, off: Style.dashOff / zoom) : []
        let layered = ink.alpha < 1 && (dashed ? dashes.count : pathCount) > 1
        if layered {
            context.setAlpha(ink.alpha)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            ink = ink.copy(alpha: 1) ?? ink
        }
        if !rings.isEmpty {
            context.addPath(rings)
            context.setFillColor(ink)
            context.fillPath()
        }
        if dashed {
            context.setStrokeColor(ink)
            context.setLineCap(.butt)
            context.setLineWidth(line)
            for piece in dashes {
                context.setLineDash(phase: 0, lengths: piece.lengths)
                context.addPath(piece.path)
                context.strokePath()
            }
        } else if !strokes.isEmpty || !lines.isEmpty || !covers.isEmpty {
            context.setStrokeColor(ink)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setLineWidth(line)
            if !strokes.isEmpty {
                context.addPath(strokes)
                context.strokePath()
            }
            for path in lines.paths {
                context.addPath(path)
                context.strokePath()
            }
            for (coverWidth, own) in covers {
                context.setLineWidth(coverWidth)
                for path in own.paths {
                    context.addPath(path)
                    context.strokePath()
                }
            }
        }
        if layered { context.endTransparencyLayer() }
        context.restoreGState()
    }

    /// Whether a closed outline is its bounds: four corners of them, one after another around it.
    private static func isRect(_ outline: [CGPoint], bounds: CGRect) -> Bool {
        outline.count == 4 && (0..<4).allSatisfy { i in
            let a = outline[i], b = outline[(i + 1) % 4]
            return (a.x == bounds.minX || a.x == bounds.maxX) && (a.y == bounds.minY || a.y == bounds.maxY) && (a.x == b.x) != (a.y == b.y)
        }
    }

    /// A ring around a rect: filled with the others (`addRing(around:line:to:)`), or, dashed, the rect itself, stroked in dashes
    /// with the other strokes.
    private static func addRing(around rect: CGRect, line: CGFloat, dashed: Bool, rings: CGMutablePath, strokes: CGMutablePath) {
        if dashed {
            strokes.addRect(rect)
            return
        }
        addRing(around: rect, line: line, to: rings)
    }

    /// What stroking a rect `line` wide paints, with square corners, as a fill: the rect grown by
    /// half the line, less (wound the other way, so rings filled together with the nonzero rule
    /// make their union) the rect shrunk by as much, if anything's left of it.
    private static func addRing(around rect: CGRect, line: CGFloat, to path: CGMutablePath) {
        path.addRect(rect.insetBy(dx: -line / 2, dy: -line / 2))
        let inner = rect.insetBy(dx: line / 2, dy: line / 2)
        guard inner.width > 0, inner.height > 0 else { return }
        path.move(to: CGPoint(x: inner.minX, y: inner.minY))
        path.addLine(to: CGPoint(x: inner.minX, y: inner.maxY))
        path.addLine(to: CGPoint(x: inner.maxX, y: inner.maxY))
        path.addLine(to: CGPoint(x: inner.maxX, y: inner.minY))
        path.closeSubpath()
    }
}

/// The paths of open shapes' outlines (an arrow's line, or the cover of one), a path for each, stroked one after another. Core
/// Graphics strokes one path of many round-capped lines by merging the strokes where they overlap, which goes super-linear where
/// thousands cross (a hover's lit arrows, all in one path: +1.9 s a frame at 2,561 at 10% zoom, +58 s at 8,700); a stroke each costs
/// a few microseconds, however many cross, and paints the same where none do.
private final class LinePaths {
    private(set) var paths: [CGMutablePath] = []

    var isEmpty: Bool { paths.isEmpty }

    /// A new path, for the next shape.
    func next() -> CGMutablePath {
        let path = CGMutablePath()
        paths.append(path)
        return path
    }
}

extension RenderContext {
    /// A shape as a frame draws it with this context: as a skeleton (`skeleton`: its kind's own, else the default one in the
    /// skeleton ink's fill), else by its kind's render. The board's frame draws each shape so, and so does a shape drawn in
    /// another's place (`drawShape(inFile:through:standingIn:)`).
    func drawAsFrameDoes(_ record: AnyShapeRecord, by definition: any ShapeDefinition, skeleton: Bool,
                         customSkeletons: [ShapeKind: any CustomSkeleton]) {
        guard skeleton else { return definition.erasedRender(record, in: self) }
        if let custom = customSkeletons[record.kind] {
            custom.erasedRenderSkeleton(record, in: self)
        } else if let geometry = shapes.geometry(of: record.id) {
            fillSkeleton(of: geometry, color: self.skeleton.fill)
        }
    }
}
