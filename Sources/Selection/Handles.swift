import AppKit
import Canvas
import Geometry

/// What pressing a handle did.
public enum HandlePress: Sendable {
    /// Wait for a drag: past the drag threshold, `dragSession` takes over.
    case drag
    /// The press did something on its own (a double-click toggle, say), so there's no drag.
    case consumed
}

/// Draggable handles on the only selected shape, unless it's read-only. The select tool finds,
/// draws and hit-tests them (in view points, `SelectionStyle.handleRadius` / `handleHitRadius`)
/// and applies the drag threshold; the definition decides what they do.
public protocol HandleProviding: ShapeDefinition {
    associatedtype Handle: Hashable & Sendable
    /// Visible handles, front to back, in world coordinates.
    func handles(of shape: ShapeRecord<Props>, in context: ShapeContext) -> [HandleLocation<Handle>]
    func pressHandle(_ handle: Handle, of shape: ShapeRecord<Props>, at pointer: Pointer, in editor: CanvasEditor) -> HandlePress
    /// Called once the pointer passes the drag threshold; `origin` is where it was pressed (world).
    func dragSession(for handle: Handle, of shape: ShapeRecord<Props>, from origin: CGPoint, in editor: CanvasEditor) -> any Session
}

public struct HandleLocation<Handle: Hashable & Sendable>: Sendable {
    public var handle: Handle
    public var point: CGPoint
    public init(_ handle: Handle, at point: CGPoint) {
        self.handle = handle
        self.point = point
    }
}

// Callable on `any HandleProviding`: the signatures don't mention `Props`.
extension HandleProviding {
    func erasedHandles(of record: AnyShapeRecord, in context: ShapeContext) -> [(handle: AnyHashable, point: CGPoint)] {
        guard let shape = record.typed(as: Props.self) else { return [] }
        return handles(of: shape, in: context).map { (AnyHashable($0.handle), $0.point) }
    }
    func erasedPressHandle(_ handle: AnyHashable, of record: AnyShapeRecord, at pointer: Pointer, in editor: CanvasEditor) -> HandlePress {
        guard let handle = handle.base as? Handle, let shape = record.typed(as: Props.self) else { return .consumed }
        return pressHandle(handle, of: shape, at: pointer, in: editor)
    }
    func erasedDragSession(for handle: AnyHashable, of record: AnyShapeRecord, from origin: CGPoint, in editor: CanvasEditor) -> (any Session)? {
        guard let handle = handle.base as? Handle, let shape = record.typed(as: Props.self) else { return nil }
        return dragSession(for: handle, of: shape, from: origin, in: editor)
    }
}

extension CanvasEditor {
    /// The only selected shape's handles, in view space, front to back: its kind's own
    /// (`HandleProviding`), then, for a shape that resizes (`resizeFrame(of:)`), those of its frame's
    /// corners and sides that show there (`ResizeHandle`), but a side's whose place its own tab lies on. A read-only shape (`registrar.readOnlyShapes`)
    /// has none: a press there is a press on the shape. Nor does the shape being edited (an arrow's
    /// label), as in tldraw: its editing view is over them; nor one whose items are selected (its rows),
    /// which are what the selection is then (E6 panel 1's row, the API drawn bare around it); items held that the shape no longer lists (a row another writer deleted) are no selection, and the handles come back.
    func visibleHandles() -> [(handle: AnyHashable, point: CGPoint)] {
        guard let id = selection, id != editingShapeID, id != editingStandIn, selectedItems == nil, let record = document[id], !isReadOnly(id) else { return [] }
        var handles: [(handle: AnyHashable, point: CGPoint)] = []
        if let definition = registry.definition(for: record.kind) as? any HandleProviding {
            handles = definition.erasedHandles(of: record, in: shapeContext).map { ($0.handle, camera.toView($0.point)) }
        }
        if let box = resizeFrame(of: record) {
            let view = camera.toView(box)
            for handle in ResizeHandle.shown(on: view, axes: registry.resizedAxes(of: record)) {
                let point = handle.point(on: view)
                // A side's under the shape's own tab would be drawn through its words, and take the press from them.
                if handle.isSide, drawnForSelection(atViewPoint: point) != nil { continue }
                handles.append((AnyHashable(handle), point))
            }
        }
        return handles
    }

    /// The only selected shape's handle under a view point: the nearest within
    /// `SelectionStyle.handleHitRadius`, else, anywhere along a side of a resizable box, that
    /// side's (`resizeSide(atViewPoint:)`). What is drawn for the shape over its side (a frame's tab, `DecorationHits`) is
    /// pressed itself, so the frame is dragged by it, selected or not. What answers a click there, a part of that (a value in the tab) or a
    /// face of the shape (the last line of a note), is pressed up to the disc of a handle beside it, and as near the side as that.
    public func handle(atViewPoint viewPoint: CGPoint) -> AnyHashable? { handleHit(atViewPoint: viewPoint)?.handle }

    /// The same, with how far the point is from the handle's center in view points (0 along a side, which has no center), for a
    /// plugin whose own buttons compete with the handles for the press (Ports' dots: the nearer is the one pressed).
    public func handleHit(atViewPoint viewPoint: CGPoint) -> (handle: AnyHashable, distance: CGFloat)? {
        // What the shape has in front of its selection takes the press (a question hung off a card), whatever handle is under it.
        if let id = selection, frontOfSelection(of: id)?.contains(camera.toWorld(viewPoint)) == true { return nil }
        let nearest = visibleHandles()
            .map { (handle: $0.handle, distance: $0.point.distance(to: viewPoint)) }
            .filter { $0.distance <= SelectionStyle.handleHitRadius }
            .min { $0.distance < $1.distance }
        if let nearest {
            let isOnDisc = nearest.distance <= SelectionStyle.handleRadius
            return isOnDisc || (drawnForSelection(atViewPoint: viewPoint)?.part == nil && !isFaceOfSelection(atViewPoint: viewPoint)) ? nearest : nil
        }
        guard let side = resizeSide(atViewPoint: viewPoint), drawnForSelection(atViewPoint: viewPoint) == nil, !isFaceOfSelection(atViewPoint: viewPoint) else { return nil }
        return (AnyHashable(side), 0)
    }

    /// Whether a click at a view point is for a face of the only selected shape, further inside its box than a handle's disc reaches.
    private func isFaceOfSelection(atViewPoint point: CGPoint) -> Bool {
        guard let id = selection, let record = document[id], let box = resizeFrame(of: record),
              camera.toView(box).insetBy(dx: SelectionStyle.handleRadius, dy: SelectionStyle.handleRadius).contains(point) else { return false }
        return face(atViewPoint: point)?.shape == id
    }

    /// What is drawn for the only selected shape outside it under a view point (`DecorationHits`), whatever of other shapes lies over it.
    private func drawnForSelection(atViewPoint point: CGPoint) -> DecorationHit? {
        guard let state = selectionState, let id = selection else { return nil }
        let world = camera.toWorld(point)
        return state.decorationHits.lazy.compactMap { hit in hit(self, world, { $0.id == id }) }.first
    }

    /// A press on one of the only selected shape's handles: a resize handle's waits for a drag; one
    /// of its kind's own, as its definition says.
    func pressHandle(_ handle: AnyHashable, with pointer: Pointer) {
        guard let id = selection, let record = document[id] else { return }
        if handle.base is ResizeHandle {
            session = PointingHandleSession(shapeID: id, handle: handle, origin: pointer.view)
            return
        }
        guard let definition = registry.definition(for: record.kind) as? any HandleProviding else { return }
        if definition.erasedPressHandle(handle, of: record, at: pointer, in: self) == .drag {
            session = PointingHandleSession(shapeID: id, handle: handle, origin: pointer.view)
        }
    }
}

/// A handle was pressed; past the drag threshold, a resize takes over for a resize handle
/// (`ResizingSession`), else the definition's drag session.
@MainActor
final class PointingHandleSession {
    let shapeID: ShapeID
    let handle: AnyHashable
    let origin: CGPoint
    init(shapeID: ShapeID, handle: AnyHashable, origin: CGPoint) {
        self.shapeID = shapeID
        self.handle = handle
        self.origin = origin
    }
}

extension PointingHandleSession: Session {
    /// A resize handle's resize cursor, else the closed hand.
    func cursor(in editor: CanvasEditor) -> CanvasCursor? {
        guard let resize = handle.base as? ResizeHandle else { return .closedHand }
        return resize.cursor(axes: editor.document[shapeID].map { editor.registry.resizedAxes(of: $0) } ?? .both)
    }

    func drag(_ pointer: Pointer, in editor: CanvasEditor) {
        guard pointer.view.distance(to: origin) > Style.dragThreshold, let next = dragSession(in: editor) else { return }
        editor.hoveredHandle = nil
        editor.session = next
        next.drag(pointer, in: editor)
    }

    /// What takes the drag over: a resize, for a resize handle; else the definition's session.
    private func dragSession(in editor: CanvasEditor) -> (any Session)? {
        let from = editor.camera.toWorld(origin)
        if let resize = handle.base as? ResizeHandle { return ResizingSession(shapeID: shapeID, handle: resize, from: from, in: editor) }
        guard let record = editor.document[shapeID],
              let definition = editor.registry.definition(for: record.kind) as? any HandleProviding else { return nil }
        return definition.erasedDragSession(for: handle, of: record, from: from, in: editor)
    }

    /// Released without a drag: drop any hint the press showed.
    func end(_ pointer: Pointer, in editor: CanvasEditor) {
        editor.hintedShapeID = nil
    }
}

/// The only selected shape's handles, in view points. They show in the select tool, and hide while
/// anything but a handle's or a canvas button's press, or a resize, is under way: a resize's follow
/// the box, the one dragged pressed. Drawn where the shape is (`drawingOffset(of:)`): with it as it glides or shakes.
struct HandlesOverlay: CanvasOverlay {
    var space: OverlaySpace { .view }
    var followsRaisedShapes: Bool { true }

    func draw(in overlay: OverlayContext) {
        let editor = overlay.editor, context = overlay.cg
        var pressed: AnyHashable?
        switch editor.session {
        case nil, is PressingButtonSession: break
        case let pointing as PointingHandleSession: pressed = pointing.handle
        case let resizing as ResizingSession: pressed = AnyHashable(resizing.handle)
        default: return
        }
        guard editor.currentToolID == .select, let shape = editor.selection, overlay.draws(shape) else { return }
        let radius = SelectionStyle.handleRadius * min(1, overlay.zoom / SelectionStyle.handleFullSizeZoom)
        let offset = editor.drawingOffset(of: shape)
        context.saveGState()
        defer { context.restoreGState() }
        // A handle under what the shape has in front of its selection is behind it.
        var toView = CGAffineTransform(translationX: offset.x - editor.camera.origin.x * overlay.zoom, y: offset.y - editor.camera.origin.y * overlay.zoom)
            .scaledBy(x: overlay.zoom, y: overlay.zoom)
        if let front = editor.frontOfSelection(of: shape)?.copy(using: &toView) { context.clip(outside: front) }
        for (handle, place) in editor.visibleHandles() {
            let center = CGPoint(x: place.x + offset.x, y: place.y + offset.y)
            func circle(_ radius: CGFloat) -> CGRect {
                CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            }
            if handle == editor.hoveredHandle || handle == pressed {
                context.setFillColor(SelectionStyle.accentFill.cgColor)
                context.fillEllipse(in: circle(SelectionStyle.handleHitRadius))
            }
            context.setFillColor(NSColor.white.cgColor)
            context.fillEllipse(in: circle(radius))
            context.setStrokeColor(SelectionStyle.accent.cgColor)
            context.setLineWidth(SelectionStyle.handleStrokeWidth)
            context.strokeEllipse(in: circle(radius))
        }
    }
}
