import Canvas
import CoreGraphics

/// What opening a shape does, for a kind whose shapes open as something other than editing in place
/// (a board-owning kind shows its board). A double-click opens a shape, and so do Return, Enter, ⌘↓
/// and the `.openSelection` command a shape alone they're given (the selection, or a context menu's):
/// by its kind's opener, else by editing it if its kind is `Editable`. At most one opener per kind,
/// plus one for every kind (`.any`), which a kind's own overrides.
public enum ShapeOpening: KeyedExtensionPoint {
    public typealias Contribution = ShapeOpener
    public static var owner: PluginID { .selection }
    public static func uniqueKeys(of _: ShapeOpener, for target: ShapeTarget) -> [AnyHashable] { [target] }
}

/// A kind's way of opening its shapes (`ShapeOpening`): what it's called, in a few words ("Open"),
/// for where it's offered, and what it does to a shape of the kind on the board shown.
public struct ShapeOpener {
    public let title: String
    public let open: @MainActor (ShapeID, CanvasEditor) -> Void
    /// Which shapes of the kind it opens, asked of a shape being opened; nil for every one. A shape it says no to is opened as
    /// if the kind had no opener: edited in place, if the kind is `Editable`.
    public let opens: (@MainActor (ShapeID, CanvasEditor) -> Bool)?

    public init(title: String, opens: (@MainActor (ShapeID, CanvasEditor) -> Bool)? = nil, open: @escaping @MainActor (ShapeID, CanvasEditor) -> Void) {
        self.title = title
        self.opens = opens
        self.open = open
    }
}

// Sugar, so opting in is one line and never names the extension point.
extension ShapeRegistrar {
    /// Opening one of this kind's shapes (a double-click, Return, ⌘↓) does `open` rather than edit
    /// it: `sub.opens("Open") { shape, editor in editor.showBoard(BoardID(owner: shape.id)) }`.
    /// With `where`, only the shapes it says yes to open so; the rest are edited in place as any shape of a kind with no opener is.
    public mutating func opens(_ title: String, where applies: (@MainActor (ShapeRecord<Definition.Props>, CanvasEditor) -> Bool)? = nil,
                               _ open: @escaping @MainActor (ShapeRecord<Definition.Props>, CanvasEditor) -> Void) {
        contribute(ShapeOpener(Definition.Props.self, title: title, where: applies, open), to: ShapeOpening.self)
    }
}

extension PluginRegistrar {
    /// How a kind another plugin registers opens, as `opens` on a kind's own registrar.
    public mutating func opens<P: ShapeProps>(_: P.Type, _ title: String, where applies: (@MainActor (ShapeRecord<P>, CanvasEditor) -> Bool)? = nil,
                                              _ open: @escaping @MainActor (ShapeRecord<P>, CanvasEditor) -> Void) {
        contribute(ShapeOpener(P.self, title: title, where: applies, open), to: ShapeOpening.self, for: .kind(P.kind))
    }
}

extension ShapeOpener {
    /// Opens a shape of one kind, found on the board shown.
    init<P: ShapeProps>(_: P.Type, title: String, where applies: (@MainActor (ShapeRecord<P>, CanvasEditor) -> Bool)? = nil,
                        _ open: @escaping @MainActor (ShapeRecord<P>, CanvasEditor) -> Void) {
        let claims = applies.map { applies -> @MainActor (ShapeID, CanvasEditor) -> Bool in
            { id, editor in editor.document[id]?.typed(as: P.self).map { applies($0, editor) } ?? false }
        }
        self.init(title: title, opens: claims) { id, editor in
            if let shape = editor.document[id]?.typed(as: P.self) { open(shape, editor) }
        }
    }
}

extension CanvasEditor {
    /// Whether `open` would do something with a shape: it's on the board shown, not kept aside, and
    /// its kind has an opener (`ShapeOpening`) that opens it, or is `Editable` and opened so (`opensByEditing`:
    /// a frame, named only as it's put down, isn't). A read-only shape of such a kind (a locked note) counts:
    /// opening it is refused, and the refusal shows (Selection shakes it), as deleting it is.
    public func canOpen(_ id: ShapeID) -> Bool {
        guard let record = document[id], !record.isOpaque else { return false }
        if let opener = selectionState?.openers[record.kind], opener.opens?(id, self) ?? true { return true }
        return opensByEditing(record.kind)
    }

    /// Whether opening a shape of a kind with no opener edits it.
    private func opensByEditing(_ kind: ShapeKind) -> Bool { (registry.definition(for: kind) as? any Editable)?.opensByEditing == true }

    /// Opens a shape on the board shown: its kind's opener, if it has one (true once it's run), else
    /// edits it (`beginEditing`: false for a kind that isn't opened so, or a read-only shape),
    /// from `point` (world units) if a press opened it, and with its `clickCount` (a double-click's
    /// 2), so the editing view puts its selection there; Return gives none.
    @discardableResult
    public func open(_ id: ShapeID, at point: CGPoint? = nil, clickCount: Int = 1) -> Bool {
        guard let record = document[id], !record.isOpaque else { return false }
        guard let opener = selectionState?.openers[record.kind], opener.opens?(id, self) ?? true else {
            return opensByEditing(record.kind) && beginEditing(id, at: point, clickCount: clickCount)
        }
        opener.open(id, self)
        return true
    }

    /// `.openSelection`'s rule: whether `openSelection(_:)` would do something with these shapes, the
    /// selection or a context menu's. They are a group whole, or a container alone that is neither opened
    /// nor edited (a frame) holding a shape to go into (tldraw's `selectFirstChildShape`), or a shape
    /// alone that can be opened (`canOpen`); never several that are no group.
    public func canOpenSelection(_ ids: [ShapeID]) -> Bool {
        selectionState?.canStepInto(ids) == true || (ids.count == 1 && canOpen(ids[0]))
    }

    /// What `.openSelection` does to these shapes: goes into a group whole (selecting its first part, one
    /// level in, in reading order) or a container alone that is neither opened nor edited (selecting the
    /// first shape in it, in reading order), bringing it into view if it is not; otherwise opens a shape
    /// alone (`open(_:at:clickCount:)`). Several that are no group are left as they are.
    public func openSelection(_ ids: [ShapeID]) {
        if let inside = selectionState?.shapesInside(ids) {
            selectedShapeIDs = inside
            revealIfOffscreen(inside)
        } else if ids.count == 1 {
            open(ids[0])
        }
    }

    /// Shows `board`, as `showBoard` does, and selects `ids` there, as one step back: going back
    /// returns to the board left, with what was selected there, not to the board shown with nothing
    /// selected. On the board shown already, it only selects them (a step when they're out of the view
    /// the person had, as any selection change). Returns whether the board is shown.
    @discardableResult
    public func showBoard(_ board: BoardID, selecting ids: [ShapeID]) -> Bool {
        guard board != self.board else {
            selectedShapeIDs = ids
            return true
        }
        guard showBoard(board) else { return false }
        selectionState?.select(ids, recording: false)
        return true
    }
}
