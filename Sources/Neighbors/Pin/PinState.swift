import Canvas
import CoreGraphics
import Geometry
import Queries
import Selection

/// Where the way back to what's pinned is drawn: a pill at the view's edge.
public struct PinMark: Equatable, Sendable {
    public let name: String
    /// In view points.
    public let rect: CGRect
    /// The way from the middle of the view to it, in radians, clockwise from the right; nil for a shape on a board this one isn't over.
    public let angle: CGFloat?
}

/// The pin, one per editor (`editor.pin`): X while a shape's connections are lit keeps them lit, so the pointer is free to go and see what
/// they are; X again, or Escape, lets go.
///
/// **What's pinned.** What is lit: the shape hovered, or the row of it, or several hovered as one; where nothing hovered is lit, the
/// selection (a row of it that stands alone, selected as an item), so the keys pin too. X with a light's keys (`registrar.pinsLights`: ⌥X)
/// pins that light's shapes, and turns a pin to them; X alone, or the same keys again, lets go. The pin itself is the reach's (`ReachState.held`:
/// what it's on, which keys, what shows and through what), and lasts as long as it does: through presses, pans, tools and boards, until the
/// shape is gone from the file or leads nowhere any more, since a pin that lit nothing would only stop hovering from working.
///
/// **The way back.** Nothing more shows while the shape is in view, which has its ring. Out of it, a pill at the view's edge names it and
/// points to it (`mark`, `PinOverlay`), or to the card that holds it on the board shown; for one on a board this one isn't over, it says the
/// board and has no way to show. A click on it, or ⇧X, goes there (`editor.goTo`, the shape in the middle; ⌘[ comes back).
///
/// Kept in no file and in no step of undo: it is how the board is looked at. With nothing pinned a frame costs one look at whether something is.
@MainActor
public final class PinState {
    private unowned let editor: CanvasEditor
    private let reach: ReachState?
    /// Whether VoiceOver is to hear what was pinned once it's known to light something.
    private var isToSay = false
    /// The keys a pin was turned from before it was known whether the new ones find anything: what it goes back to if they don't.
    private var turnedFrom: Modifiers?

    init(editor: CanvasEditor) {
        self.editor = editor
        reach = editor.reach
        reach?.heldAnswered = { [weak self] in self?.answered() }
    }

    /// What's pinned, the first of several pinned as one.
    public var pinned: PartAddress? { reach?.held?.subject.place }

    // MARK: Pinning

    /// Whether X does anything, with a light's keys or none: something is pinned, or could be with them.
    public func canPress(_ keys: Modifiers = []) -> Bool { editor.canStepSelection && (pinned != nil || pinnable(with: keys) != nil) }

    /// X, with a light's keys or none: pins what is lit, turns the pin to those keys' lights, or lets go.
    public func press(_ keys: Modifiers = []) {
        guard editor.canStepSelection, let reach else { return }
        guard let held = reach.held else {
            if let subject = pinnable(with: keys) { pin(subject, keys) }
            return
        }
        if keys.isEmpty || keys == held.keys { return unpin() }
        // Nothing to turn to: it stays as it is, or goes back to it once an answer says so.
        let finds = reach.finds(keys)
        guard finds != false else { return }
        if finds == nil { turnedFrom = turnedFrom ?? held.keys }
        pin(held.subject, keys)
    }

    /// Lets go: what is hovered has the lights again.
    public func unpin() {
        guard let reach, reach.held != nil else { return }
        reach.letGo()
        isToSay = false
        turnedFrom = nil
        didChange()
        editor.announce(PinStyle.unpinned)
    }

    private func pin(_ subject: ReachState.Hovered, _ keys: Modifiers) {
        guard let reach else { return }
        isToSay = true
        reach.hold(ReachState.Held(subject: subject, keys: keys))
        didChange()
        answered()
    }

    /// What X would pin: what's hovered, unless it's known to lead nowhere with these keys, and then the selection.
    private func pinnable(with keys: Modifiers) -> ReachState.Hovered? {
        if let lit = reach?.shownNow(), reach?.finds(keys) != false { return lit }
        return selected
    }

    /// The row the keys are on, else the selection, as something to pin.
    private var selected: ReachState.Hovered? {
        if let row = editor.focusedRow, let part = row.part, let record = editor.document[row.shape], editor.registry.standsAlone(part: part, of: record) {
            return ReachState.Hovered(place: row, shapes: [row.shape])
        }
        if let items = editor.selectedItems, items.ids.count == 1, let row = items.ids[0].base as? PartID, let record = editor.document[items.shape],
           editor.registry.isConnectable(part: row, of: record), editor.registry.standsAlone(part: row, of: record) {
            return ReachState.Hovered(place: PartAddress(items.shape, part: row), shapes: [items.shape])
        }
        let shapes = editor.selectedShapeIDs
        return shapes.first.map { ReachState.Hovered(place: PartAddress($0), shapes: shapes).together(in: editor) }
    }

    /// An answer for what's pinned landed: it lights something, or it's let go of.
    private func answered() {
        guard let reach, let held = reach.held, let finds = reach.finds(held.keys) else { return }
        let before = turnedFrom
        turnedFrom = nil
        guard finds else {
            if let before { return pin(held.subject, before) }
            reach.letGo()
            didChange()
            if isToSay { editor.announce(PinStyle.nothing) }
            isToSay = false
            return
        }
        if isToSay { editor.announce(PinStyle.pinned(editor.neighborName(of: held.subject))) }
        isToSay = false
    }

    private func didChange() {
        editor.canvasButtonsDidChange()
        editor.setNeedsDisplay()
    }

    // MARK: The way back

    /// Whether there is something pinned to go to.
    public var canGo: Bool { pinned != nil && editor.canStepSelection }

    /// Goes to what's pinned, on whatever board, as one step back: selected, in the middle of the view.
    public func go() {
        guard canGo, let subject = reach?.held?.subject else { return }
        editor.navigate {
            editor.goTo(subject.shapes, centering: true)
            guard let row = subject.place.part, let record = editor.document[subject.place.shape],
                  editor.registry.parts(of: record)?.contains(where: { $0.id == row }) == true else { return }
            editor.selectItems([AnyHashable(row)], of: subject.place.shape)
        }
    }

    /// Where the pill is; nil while nothing is pinned, while what is can be seen, and while the camera is on its way somewhere: it stands
    /// still at the edge, so it comes once the camera has arrived.
    public var mark: PinMark? {
        guard let subject = reach?.held?.subject, editor.camera == editor.cameraTarget else { return nil }
        let place = place(of: subject), view = editor.clearView
        if let place, EdgeLayout.isIn(place, view.rect) { return nil }
        let name = editor.document[subject.place.shape] != nil ? editor.neighborName(of: subject) : editor.neighborNameWithBoard(of: subject)
        var occupied = view.covered
        let (rect, angle) = EdgeLayout.place(PinOverlay.pill(named: name, hasWay: place != nil).size, for: place, in: view.rect, clearOf: &occupied)
        return PinMark(name: name, rect: rect, angle: angle)
    }

    /// Where it's drawn on the board shown, in view points: the row, the shape or shapes, or the card that holds them; nil where none is.
    private func place(of subject: ReachState.Hovered) -> CGRect? {
        let context = editor.shapeContext, shape = subject.place.shape
        let bounds: CGRect?
        if editor.document[shape] == nil {
            bounds = editor.file.shape(on: editor.board, holding: shape).flatMap { context.bounds(of: [$0]) }
        } else if let row = subject.place.part, let frame = context.geometry(of: shape)?.parts.frame(row) {
            bounds = frame.whole
        } else {
            bounds = context.bounds(of: subject.shapes)
        }
        return bounds.map { editor.camera.toView($0) }
    }
}

extension PinState: EditorService {
    /// Deleted, it's let go of, and one of several pinned as one leaves the rest pinned; undone, it stays so.
    public func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard let reach, let held = reach.held,
              changes.replacedDocument || !changes.removed.isEmpty || !changes.elsewhere.isEmpty || !changes.boardsReached.isEmpty else { return }
        let shapes = held.subject.shapes, left = shapes.filter { editor.shape(inFile: $0) != nil }
        guard left.count < shapes.count else { return }
        guard let first = left.first else { return unpin() }
        reach.hold(ReachState.Held(subject: ReachState.Hovered(place: PartAddress(first), shapes: left).together(in: editor), keys: held.keys))
        didChange()
    }

    public func boardDidSettle(_ change: BoardChange, in editor: CanvasEditor) {
        if pinned != nil { didChange() }
    }

    /// Escape lets go of the pin before it goes out of what is selected, and after all that is nearer: a press, a tool, a part with the
    /// keyboard, a row selected.
    public func cancelWasPressed(in editor: CanvasEditor) -> Bool {
        guard pinned != nil, editor.canStepSelection, editor.currentToolID == editor.registry.defaultTool, !editor.hasFocusedPart,
              editor.selectedItems == nil else { return false }
        unpin()
        return true
    }
}
