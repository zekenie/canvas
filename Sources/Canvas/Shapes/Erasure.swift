import AppKit
import CanvasRPC

// The core calls definitions through these. Their signatures don't mention `Props`, so they're
// callable on `any ShapeDefinition`. Inserting a record checks that its kind's definition accepts
// it (`erasedAccepts`), so the casts below only fail for records that bypassed that.
extension ShapeDefinition {
    var kind: ShapeKind { Props.kind }
    var kindCodec: KindCodec { KindCodec(Props.self) }
    var propsType: any ShapeProps.Type { Props.self }
    var ownPropertyNames: [String] { Props.properties.names }
    /// Whether its props have a member that names shapes (`ShapeNaming`).
    var propsNameShapes: Bool { !Props.properties.namingProperties.isEmpty }

    /// The kind's own properties, as an object schema.
    func propsSchema(in definitions: inout SchemaDefinitions) -> JSONObject {
        Props.properties.objectSchema(in: &definitions)
    }

    func erasedAccepts(_ record: AnyShapeRecord) -> Bool {
        record.kind == Props.kind && record.props is Props
    }
    func erasedRender(_ record: AnyShapeRecord, in context: RenderContext) {
        record.typed(as: Props.self).map { render($0, in: context) }
    }
    func erasedGeometry(of record: AnyShapeRecord, in context: ShapeContext) -> ShapeGeometry? {
        record.typed(as: Props.self).map { geometry(of: $0, in: context) }
    }
    func erasedHitTest(_ point: CGPoint, on record: AnyShapeRecord, in context: ShapeContext) -> Bool {
        record.typed(as: Props.self).map { hitTest(point, on: $0, in: context) } ?? false
    }
    func erasedIndicatorPath(of record: AnyShapeRecord, in context: ShapeContext) -> CGPath? {
        record.typed(as: Props.self).map { indicatorPath(of: $0, in: context) }
    }
}

extension Editable {
    func erasedEditingView(for record: AnyShapeRecord, editor: CanvasEditor) -> EditingView? {
        record.typed(as: Props.self).map {
            makeEditingView(for: $0, context: EditContext(shapeID: record.id, startPoint: editor.editingStartPoint,
                                                          startClickCount: editor.editingStartClickCount, editor: editor))
        }
    }
    func erasedDiscardsWhenEditingEnds(_ record: AnyShapeRecord, isNew: Bool, in context: ShapeContext) -> Bool {
        record.typed(as: Props.self).map { discardsWhenEditingEnds($0, isNew: isNew, in: context) } ?? false
    }
    func erasedOpensToRead(_ record: AnyShapeRecord, at point: CGPoint?, in context: ShapeContext) -> Bool {
        record.typed(as: Props.self).map { opensToRead($0, at: point, in: context) } ?? false
    }
    func erasedEditingFrame(of record: AnyShapeRecord, in context: ShapeContext) -> CGRect? {
        record.typed(as: Props.self).flatMap { editingFrame(of: $0, in: context) }
    }
}

extension PointedShape {
    func erasedPointedRows(of record: AnyShapeRecord) -> [PartName]? {
        record.typed(as: Props.self).map { pointedRows(of: $0) }
    }
}

extension PartedShape {
    func erasedParts(of record: AnyShapeRecord) -> [PartName]? {
        record.typed(as: Props.self).map { parts(of: $0) }
    }
    func erasedRemoving(_ parts: Set<PartID>, from record: AnyShapeRecord) -> AnyShapeRecord? {
        guard var typed = record.typed(as: Props.self), let props = removing(parts, from: typed) else { return nil }
        typed.props = props
        var removed = AnyShapeRecord(typed)
        removed.meta = record.meta
        return removed
    }
}

extension ShowingShapes {
    func erasedShownShape(of record: AnyShapeRecord, in context: ShapeContext) -> ShapeID? {
        record.typed(as: Props.self).flatMap { shownShape(of: $0, in: context) }
    }
    func erasedShownTransform(of record: AnyShapeRecord, in context: ShapeContext) -> CGAffineTransform? {
        record.typed(as: Props.self).flatMap { shownTransform(of: $0, in: context) }
    }
}

extension LaidOutBox {
    func erasedLaidOut(of record: AnyShapeRecord, in context: ShapeContext) -> LaidOutSize? {
        record.typed(as: Props.self).map { LaidOutSize(size: laidOutSize(of: $0, in: context), anchor: laidOutAnchor(of: $0, in: context)) }
    }
}

extension CustomSkeleton {
    func erasedRenderSkeleton(_ record: AnyShapeRecord, in context: RenderContext) {
        record.typed(as: Props.self).map { renderSkeleton($0, in: context) }
    }
}

extension CustomSkeletonOutline {
    func erasedSkeletonIndicatorPath(of record: AnyShapeRecord, in context: ShapeContext) -> CGPath? {
        record.typed(as: Props.self).flatMap { skeletonIndicatorPath(of: $0, in: context) }
    }
}

extension StrokedShape {
    func erasedLineWidth(of record: AnyShapeRecord, in context: ShapeContext) -> CGFloat? {
        record.typed(as: Props.self).map { lineWidth(of: $0, in: context) }
    }

    func erasedLinePath(of record: AnyShapeRecord, in context: ShapeContext) -> CGPath? {
        record.typed(as: Props.self).map { linePath(of: $0, in: context) }
    }

    func erasedStrokes(of record: AnyShapeRecord, in context: ShapeContext) -> ShapeStrokes? {
        record.typed(as: Props.self).map {
            ShapeStrokes(width: lineWidth(of: $0, in: context), path: linePath(of: $0, in: context), line: bodyPath(of: $0, in: context),
                         ends: endsPath(of: $0, in: context))
        }
    }
}

extension CustomTranslation {
    func erasedBeginTranslation(of record: AnyShapeRecord, movingWith moving: Set<ShapeID>,
                                in transaction: inout Transaction) -> (@MainActor (CGPoint, inout Transaction) -> Void)? {
        guard let shape = record.typed(as: Props.self) else { return nil }
        let translation = beginTranslation(of: shape, movingWith: moving, in: &transaction)
        let id = record.id
        return { delta, transaction in
            let shapes = transaction.shapes           // read before update: no overlapping access
            transaction.update(id, as: Props.self) { translation.move(delta, &$0, shapes) }
        }
    }
}

extension DerivedProps {
    func erasedDerive(_ record: inout AnyShapeRecord) {
        guard var shape = record.typed(as: Props.self) else { return }
        derive(&shape.props)
        record.props = shape.props
    }
}

extension FitsLines {
    func erasedFit(_ record: inout AnyShapeRecord, to line: ContentLine) {
        guard var shape = record.typed(as: Props.self) else { return }
        fit(&shape, to: line)
        record.props = shape.props
    }
}

extension CustomSizing {
    func erasedSize(_ record: inout AnyShapeRecord, to frame: CGRect, giving axes: SizeAxes, in context: ShapeContext) {
        guard var shape = record.typed(as: Props.self) else { return }
        size(&shape, to: frame, giving: axes, in: context)
        record.props = shape.props
        // A kind may keep its size in a property added to it (a time slot).
        record.added = shape.added
    }
    func erasedIsResizable(_ record: AnyShapeRecord, in context: ShapeContext) -> Bool {
        record.typed(as: Props.self).map { isResizable($0, in: context) } ?? false
    }
    func erasedResizedAxes(of record: AnyShapeRecord) -> SizeAxes {
        record.typed(as: Props.self).map { resizedAxes(of: $0) } ?? .both
    }
}

extension PaintOrderAnchored {
    func erasedPaintAnchor(of record: AnyShapeRecord, in document: CanvasDocument) -> PaintAnchor? {
        record.typed(as: Props.self).flatMap { shape in
            paintAnchor(of: shape, in: document).map { PaintAnchor(shape: $0, below: paintsBelowAnchor(shape, in: document)) }
        }
    }
    func erasedPaintsBehind(_ record: AnyShapeRecord) -> [ShapeID]? {
        record.typed(as: Props.self).flatMap { paintsBehind($0) }
    }
    func erasedPaintAnchorFollowsContainment(of record: AnyShapeRecord) -> [ShapeID] {
        record.typed(as: Props.self).map { paintAnchorFollowsContainment(of: $0) } ?? []
    }
}

/// Where a shape painted by anchor goes (`PaintOrderAnchored`): just above its anchor, or just below it.
struct PaintAnchor: Hashable {
    let shape: ShapeID
    let below: Bool
}

extension ShapeReferencing {
    /// Nil if the kind can't let go of a shape it names; the record's own props, typed, otherwise.
    func erasedRemappingReferences(of record: AnyShapeRecord, _ map: (ShapeID) -> ShapeID?, in context: ShapeContext) -> (any ShapeProps)?? {
        record.typed(as: Props.self).map { remappingReferences(of: $0, map, in: context) }
    }
    func erasedBoundParts(of record: AnyShapeRecord) -> [PartAddress] {
        record.typed(as: Props.self).map { boundParts(of: $0) } ?? []
    }
    func erasedMovingParts(of record: AnyShapeRecord, _ move: (PartAddress) -> PartAddress) -> (any ShapeProps)? {
        record.typed(as: Props.self).flatMap { movingParts(of: $0, move) }
    }
}

extension AnyShapeRecord {
    /// This shape with every shape it names passed through `map`: what a copy of it should be, once
    /// `map` gives each copied shape its copy's id and nil for the rest. First what its kind binds
    /// (`ShapeReferencing`), as the kind says: nil lets a binding go. Then every name in its props
    /// and added values (`ShapeNaming`, for `registry.namingKinds`): nil keeps a name as it is, since
    /// a name may outlive its shape. Itself for a kind that names no shape, one no installed plugin
    /// defines, or a shape kept aside. Nil if its kind can't let go of a shape `map` drops, one
    /// `context` doesn't have.
    @MainActor
    public func remappingReferences(_ map: (ShapeID) -> ShapeID?, in context: ShapeContext) -> AnyShapeRecord? {
        remappingReferences(map, naming: map, in: context)
    }

    /// As `remappingReferences(_:in:)`, with bindings passed through `bind` and names through
    /// `name`: what a copy of a shape on one board of a copied tree should be, whose bindings are
    /// to shapes on its own board (copied with it, or let go) and whose names may be of shapes
    /// copied with it on any board of the tree (renamed) or anywhere else (kept).
    @MainActor
    public func remappingReferences(_ bind: (ShapeID) -> ShapeID?, naming name: (ShapeID) -> ShapeID?,
                                    in context: ShapeContext) -> AnyShapeRecord? {
        let names = context.registry.namingKinds.contains(kind) && !isOpaque
        var record = self
        if let definition = context.registry.definition(for: kind) as? any ShapeReferencing,
           let remapped = definition.erasedRemappingReferences(of: self, bind, in: context) {
            guard let props = remapped else { return nil }
            record.props = props
        }
        if names { record.renameNamedShapes(name, in: context.registry) }
        return record
    }

    /// The shapes it's bound to (`ShapeReferencing`): those that must be on its board, as an
    /// arrow's ends must. Not those it only names (`ShapeNaming`), which may be gone. Each once, in
    /// the order its kind meets them; none for a kind that binds nothing, or a shape kept aside.
    @MainActor
    public func boundShapes(in context: ShapeContext) -> [ShapeID] {
        guard let definition = context.registry.definition(for: kind) as? any ShapeReferencing else { return [] }
        var bound: [ShapeID] = []
        _ = definition.erasedRemappingReferences(of: self, { id in
            if !bound.contains(id) { bound.append(id) }
            return id
        }, in: context)
        return bound
    }

    /// The parts of shapes it's bound to (`ShapeReferencing.boundParts`): an arrow's end at a row. None for a kind that
    /// binds no part, or a shape kept aside.
    @MainActor
    public func boundParts(in registry: Registry) -> [PartAddress] {
        guard !isOpaque, let definition = registry.definition(for: kind) as? any ShapeReferencing else { return [] }
        return definition.erasedBoundParts(of: self)
    }

    /// It, with every part it's bound to passed through `move` (`ShapeReferencing.movingParts`); nil when nothing changed.
    @MainActor
    public func movingParts(in registry: Registry, _ move: (PartAddress) -> PartAddress) -> AnyShapeRecord? {
        guard !isOpaque, let definition = registry.definition(for: kind) as? any ShapeReferencing,
              let props = definition.erasedMovingParts(of: self, move) else { return nil }
        var record = self
        record.props = props
        return record
    }

    /// Whether it's bound to some of `shapes` and to nothing else (`boundShapes(in:)`): what goes with
    /// them, as an arrow between two of a container's shapes does. False for a shape bound to nothing.
    @MainActor
    public func isBound(onlyTo shapes: Set<ShapeID>, in context: ShapeContext) -> Bool {
        let bound = boundShapes(in: context)
        return !bound.isEmpty && bound.allSatisfy(shapes.contains)
    }
}

extension ShapeContext {
    /// The shapes a copy of `shapes` takes along: each one bound only to shapes among them, when at least one of
    /// those is of a kind that takes bound shapes (`TakesBoundShapes`), so two copied shapes of such a kind keep what
    /// is bound between them (an arrow from one to the other) whether it was selected or not. It is the rule a move
    /// across boards has for what rides along (`isBound(onlyTo:)`), offered to whoever copies; in document order,
    /// none already among `shapes`, and none for a list with no such kind, which costs a set lookup a shape. A copy
    /// departs from tldraw here, whose copy keeps a binding only for a shape among those given; it is scoped to
    /// taking kinds, so every other kind copies as it did.
    @MainActor
    public func takenAlong(by shapes: Set<ShapeID>) -> [ShapeID] {
        let taking = registry.takingBoundKinds, kinds = registry.referencingKinds
        guard !taking.isEmpty, !kinds.isEmpty, shapes.contains(where: { id in document[id].map { taking.contains($0.kind) } ?? false })
        else { return [] }
        var along: [ShapeID] = []
        document.shapes.forEach { record in
            guard kinds.contains(record.kind), !shapes.contains(record.id), !record.isOpaque else { return }
            let bound = record.boundShapes(in: self)
            guard !bound.isEmpty, bound.allSatisfy(shapes.contains), bound.contains(where: { id in document[id].map { taking.contains($0.kind) } ?? false })
            else { return }
            along.append(record.id)
        }
        return along
    }
}
