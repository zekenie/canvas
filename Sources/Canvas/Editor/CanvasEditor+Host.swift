import AppKit
import CoreGraphics
import Foundation
import Geometry

// The hosting view's side of the editor: `CanvasView` (and test harnesses) feed input in and ask
// for the cursor and the editing view. It's SPI: only modules that `@_spi(Host) import Canvas`
// see it, and build.sh lets only the ui, testsupport and test layers do that, so plugins can't
// call it. Drawing is in CanvasEditor+Drawing.swift.
extension CanvasEditor {
    /// A press's session's, else its tool's while it runs (the hand held during a drag is the next
    /// press's); with none, the open hand while it's held, else the tool's.
    @_spi(Host) public var cursor: CanvasCursor {
        if let session { return session.cursor(in: self) ?? currentTool.cursor(in: self) }
        return isHandHeld ? .openHand : currentTool.cursor(in: self)
    }

    /// The help the view shows as the system tooltip under the pointer: the current tool's (`Tool.help`),
    /// nil while a press runs or the hand is held (and off the canvas, as a tool clears its hover on `pointerExited`). Set again whenever the
    /// cursor is (`refreshCursor`).
    @_spi(Host) public var pointerHelp: String? {
        guard session == nil, !isHandHeld else { return nil }
        return currentTool.help(in: self)
    }

    /// Has the board a file opens on shown as any board is at a first visit (`showBoard`), its shapes and its floor fitted into the view, once the
    /// view has a size. For a file whose view nobody remembers; before its window is on screen.
    @_spi(Host) public func fitOnArrival() { fitsOnArrival = true }

    /// Whether the camera is still being fitted for that, as the window comes to its size and its chrome to its place: no zoom of the person's.
    @_spi(Host) public var isArriving: Bool {
        fitsOnArrival || keptView.map { $0.isArrival && scheduler.now < $0.until && cameraTarget == $0.camera } == true
    }

    /// The view's new size, in view points.
    @_spi(Host) public func viewportDidResize(to size: CGSize) {
        viewportSize = size
        if fitsOnArrival, !unobscuredViewport.isEmpty {
            if let fit = boardFit(maxZoom: 1) {
                animateCamera(to: fit, duration: .zero)
                keptView = KeptView(rect: boardBounds, keeping: .board(maxZoom: 1), camera: fit, until: scheduler.now + Style.viewSettle, isArrival: true)
            }
            fitsOnArrival = false
        }
        keepViewAfterViewChange()
        cardFollowsCamera()
    }

    /// A press begins an undo step: everything it commits, through its release, is one. While the
    /// hand is held (`isHandHeld`), it pans, as the Hand's does.
    @_spi(Host) public func pointerDown(_ event: PointerEvent) {
        pointerIsOverCanvas = true
        var pointer = sample(event)
        pointer.isControlClick = event.modifiers.contains(.control)
        pointer.activatesWindow = event.activatesWindow
        if isHandHeld {
            beginPan(pointer)
            return
        }
        guard !currentTool.ignoresPress(pointer, in: self) else { return }
        // A press the card takes (a click on the board that writes into a field) is its plugin's alone.
        if let card = shownCard, !pressIsOnCard(pointer.world), card.claimsPress?(pointer.world) == true {
            card.pressed?(pointer.world)
            return
        }
        dismissPopover()
        // Before the press's step opens, so the card's closes at depth 0. A press on the rect it hangs
        // from is its plugin's to answer.
        if !pressIsOnCard(pointer.world) { closeCard(.pressedElsewhere) }
        menuWaiting = nil
        tracker.resetVelocity()
        stopCameraMotion()
        endGlides()
        endEditing()
        undoHistory.pressBegan()
        pressLocation = pointer.view
        pressDragged = false
        lastPointer = pointer
        pressPointer = pointer
        currentTool.pointerDown(pointer, in: self)
        tellBoardPressed()
        refreshCursor()
    }

    /// A press of the mouse's middle button: it pans, as the Hand's does,
    /// whatever the tool, which stays the tool, and editing goes on. Its drags and its release come
    /// through `pointerDragged` and `pointerUp`. Returns false, doing nothing, while a press is under
    /// way: then its drags and release are the host's to drop.
    @_spi(Host) public func panPointerDown(_ event: PointerEvent) -> Bool {
        guard session == nil else { return false }
        pointerIsOverCanvas = true
        beginPan(sample(event))
        return true
    }

    /// A pan (the Hand's session) from a press, whatever the tool: the camera stops, the press is a
    /// step that commits nothing, and editing goes on.
    private func beginPan(_ pointer: Pointer) {
        dismissPopover()
        if !pressIsOnCard(pointer.world) { closeCard(.pressedElsewhere) }
        menuWaiting = nil
        tracker.resetVelocity()
        stopCameraMotion()
        endGlides()
        undoHistory.pressBegan()
        pressLocation = pointer.view
        pressDragged = false
        lastPointer = pointer
        pressPointer = pointer
        session = HandSession(press: pointer.view)
        refreshCursor()
    }

    @_spi(Host) public func pointerDragged(_ event: PointerEvent) {
        let pointer = sample(event)
        pressPointer = pointer
        session?.drag(pointer, in: self)
        dragDidReachSession(pointer)
        refreshCursor()
    }

    @_spi(Host) public func pointerUp(_ event: PointerEvent) {
        let pointer = sample(event)
        stopEdgeScrolling()
        pressLocation = nil
        lastPointer = nil
        pressPointer = pointer
        // Only what the release itself asks for: what was asked while the press lasted is not the new shape's editing view's.
        askedAtRelease = nil
        if let finished = session {
            finished.end(pointer, in: self)
            if session === finished { session = nil }
        }
        // The session may have switched tools; the current one picks up the hover, or, while the
        // hand is held (pressed during the drag, when the tool heard nothing of it), hears the pointer
        // leave, so nothing it showed for the hover stays up (a port's dots).
        if session == nil {
            if isHandHeld { currentTool.pointerExited(in: self) } else { currentTool.pointerMoved(pointer, in: self) }
        }
        undoHistory.pressEnded()
        pressPointer = nil
        keepInViewAfterRelease()
        refreshCursor()
    }

    @_spi(Host) public func pointerMoved(_ event: PointerEvent) {
        pointerIsOverCanvas = true
        let pointer = sample(event)
        guard session == nil, !isHandHeld else { return }
        currentTool.pointerMoved(pointer, in: self)
        refreshCursor()
    }

    /// The pointer is at `location` (view points), as a gesture that isn't a move says: a trackpad's
    /// smart zoom, which reaches a window that isn't key, where the canvas heard no move, and before
    /// the pointer has moved in a window just opened or brought forward. Only where the pointer is
    /// (`pointerWorldLocation`) changes: nothing is hovered, the tool hears nothing, and the jump
    /// makes no speed.
    @_spi(Host) public func pointerLocated(at location: CGPoint) {
        pointerIsOverCanvas = true
        tracker.relocate(location)
    }

    @_spi(Host) public func pointerExited() {
        pointerIsOverCanvas = false
        if session == nil { currentTool.pointerExited(in: self) }
    }

    /// The keys held now (from the view's flagsChanged). A released key counts as held for
    /// `Style.modifierReleaseDelay` longer, so letting go of ⌥ and the mouse together keeps ⌥.
    @_spi(Host) public func modifiersChanged(held: Modifiers) {
        hold(held)
        let released = heldModifiers.subtracting(held)
        heldModifiers = held
        if !released.isEmpty {
            recentlyReleased.formUnion(released)
            releaseTimer?.cancel()
            releaseTimer = scheduler.schedule(after: Style.modifierReleaseDelay) { [weak self] in
                guard let self else { return }
                recentlyReleased = []
                dispatchModifiers(heldModifiers)
            }
        }
        dispatchModifiers(held.union(recentlyReleased))
    }

    /// The keys held now, from a change anywhere in the canvas's window, which reaches the canvas's
    /// own `flagsChanged` only while it's in the responder chain (not while a panel's field or the
    /// table of contents has the keyboard), or none as the window stops being key: `modifiersHeld`
    /// alone. The tool and a session hear only the canvas's own (`modifiersChanged(held:)`).
    @_spi(Host) public func modifiersChangedInWindow(held: Modifiers) { hold(held) }

    private func hold(_ held: Modifiers) {
        if held != modifiersHeld { modifiersHeld = held }
    }

    /// A secondary click (a right-click, or a Control-click): the menu to open there, from the
    /// plugin that claims it (`registrar.menuForSecondaryClick`). Nil, the click does nothing: no
    /// plugin claims it, it has nothing to show, or a press is under way.
    @_spi(Host) public func menu(for event: PointerEvent) -> NSMenu? {
        guard session == nil, let make = registry.secondaryClickMenu else { return nil }
        let pointer = Pointer(view: event.location, world: camera.toWorld(event.location), modifiers: event.modifiers,
                              clickCount: event.clickCount, isControlClick: event.modifiers.contains(.control))
        guard let menu = make(self, pointer) else { return nil }
        stopCameraMotion()
        tellBoardPressed()
        return menu
    }

    /// The menu for the selection (a menu bar's Shape menu), made as it is asked for, from the plugin that
    /// claims it (`registrar.menuForSelection`): the items a secondary click on the selected shapes
    /// would open, less `commands`, which a menu bar item already runs. Nil: no plugin claims it,
    /// nothing is selected, or nothing is left to show.
    @_spi(Host) public func menuForSelection(omitting commands: Set<CanvasCommand>) -> NSMenu? {
        guard let make = registry.selectionMenu else { return nil }
        return make(self, commands, false)
    }

    /// The selection's menu as it is popped under the selection (a key, VoiceOver's Show Menu): the items
    /// of `menuForSelection(omitting: [])` less the one that pops it.
    @_spi(Host) public func menuForPoppedSelection() -> NSMenu? {
        guard let make = registry.selectionMenu else { return nil }
        return make(self, [], true)
    }

    /// A key pressed on the canvas: the plugin that claims key strokes (`registrar.keyStrokes`) says
    /// what it does. False if none does anything with it; the view then gives it to AppKit. What it
    /// commits is one undo step, with what its repeats commit while it's held (a held arrow key's
    /// nudges), until anything else happens.
    @_spi(Host) public func keyDown(_ stroke: KeyStroke) -> Bool {
        dismissPopover()
        guard !isBoardCovered, let handle = registry.keyStrokeHandler else { return false }
        return undoHistory.key(stroke) { handle(self, stroke) }
    }

    /// A key let go on the canvas: the plugin that claims key releases (`registrar.keyReleases`)
    /// hears it, for a key that does something while held (Space's pan), and the step its strokes
    /// held open for their repeats (a held arrow key's nudges) closes.
    @_spi(Host) public func keyUp(_ stroke: KeyStroke) {
        registry.keyReleaseHandler?(self, stroke)
        undoHistory.keyReleased(stroke)
    }

    /// The canvas view took the keyboard, or gave it up (`hasKeyboard`): a frame is asked for when it
    /// changes.
    @_spi(Host) public func keyboardDidChange(hasKeyboard: Bool) {
        guard hasKeyboard != canvasHasKeyboard else { return }
        canvasHasKeyboard = hasKeyboard
        setNeedsDisplay()
    }

    /// What a picture of the board away from the canvas (the minimap) shows as the view: the camera, but while the canvas goes a way that
    /// leaves some of the board out (`animateCamera(to:duration:along:seen:)`), how far along all of it that is.
    @_spi(Host) public var cameraOnPictures: Camera { seenCamera ?? camera }

    /// Whether any of the canvas can be seen (`isOnScreen`, which asks the host's `onScreen`) may have changed: its window came out from
    /// behind others or went behind them, was minimized, hidden, or shown again.
    @_spi(Host) public func onScreenDidChange() {
        tellOnScreen()
    }

    /// Every key let go at once, as far as the canvas can tell: it lost the keyboard, or its window
    /// stopped being key, or a menu took over the keys, so no key's release will reach it.
    @_spi(Host) public func keysReleased() {
        registry.keyReleaseHandler?(self, nil)
        undoHistory.keyReleased(nil)
    }

    /// The editing view for the shape being edited (the view asks when `editingShapeID` changes).
    @_spi(Host) public func makeEditingView() -> EditingView? {
        guard let id = editingShapeID, let record = editingStandIn == nil ? document[id] : shape(inFile: id),
              let definition = registry.definition(for: record.kind) as? any Editable else { return nil }
        return definition.erasedEditingView(for: record, editor: self)
    }

    /// Where the shape being edited has its editing view, in the board shown's world units (`Editable.editingFrame`; for
    /// a shape edited through a stand-in, where the stand-in shows it): nil while nothing is edited. The view's bounds
    /// are `editingViewBounds`.
    @_spi(Host) public var editingFrame: CGRect? { editingShapeID.flatMap(editingFrame(of:)).map(shownOnBoard) }

    /// The editing view's bounds: its editing frame's size in the shape's own world units, at the origin, so AppKit scales
    /// what it draws with the zoom and, edited through a stand-in, the stand-in's scale. Nil while nothing is edited.
    @_spi(Host) public var editingViewBounds: CGRect? {
        editingShapeID.flatMap(editingFrame(of:)).map { CGRect(origin: .zero, size: $0.size) }
    }

    /// Where a shape of an `Editable` kind has its editing view, in world units of its own board: the board shown's, but
    /// for the shape edited through a stand-in, on whichever board it is. Edited or not, so what would type over a shape knows
    /// whether the shape's own editor reaches there.
    public func editingFrame(of id: ShapeID) -> CGRect? {
        guard editingStandIn != nil, id == editingShapeID else {
            guard let record = document[id], let definition = registry.definition(for: record.kind) as? any Editable else { return nil }
            return definition.erasedEditingFrame(of: record, in: shapeContext)
        }
        guard let record = shape(inFile: id), let board = file.board(containing: id),
              let definition = registry.definition(for: record.kind) as? any Editable else { return nil }
        let context = ShapeContext(document: contents(of: board), registry: registry, camera: camera, index: nil, layout: layoutSource)
        return definition.erasedEditingFrame(of: record, in: context)
    }

    private func sample(_ event: PointerEvent) -> Pointer {
        tracker.sample(event.location, at: event.timestamp)
        hold(event.modifiers)
        return Pointer(view: event.location, world: camera.toWorld(event.location),
                       modifiers: event.modifiers.union(recentlyReleased), clickCount: event.clickCount)
    }

    private func dispatchModifiers(_ modifiers: Modifiers) {
        if let session {
            session.modifiersChanged(modifiers, in: self)
        } else {
            currentTool.modifiersChanged(modifiers, in: self)
        }
    }
}
