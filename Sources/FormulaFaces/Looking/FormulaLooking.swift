import Adornments
import AppKit
import Canvas
import Formulas
import Geometry
import Observation
import Selection
import Topology

/// Resting on an answer: what the pointer rests on or the keys have is lit (what the answer was worked out from, at the strength it had,
/// the formula said in a pill after the type's name) and lets go as it moves off. One per editor (`editor.formulaFaces`); it never writes
/// the document.
///
/// **What is looked at.** By the keys: the value that has the keyboard (a part focused with ⌥Tab, a row stopped on in a note being
/// edited: `FormulaLight.focused`), lit at once, let go as the focus moves off. By the pointer: the value of a formula under it
/// (`editor.hoveredSpot`), lit after `FacesStyle.rest` of rest, the one lit before still lit until then; held while the pointer is on the
/// shape it is about, its chips or its pill, let go `FacesStyle.release` after it leaves them. A drag, a press and editing begun let go at
/// once, as does Escape, and the value the pointer is still on then is not lit again until the pointer has been off it.
///
/// **What lights.** The look is worked out over the engine's workings (`ReachWalk`): the first level whole, what lies deeper at most
/// `FacesStyle.deeperWorkings`, the strongest first. A newer look drops an older one's. A commit or a landing while one is lit, or is
/// being worked out, has it worked out again once they stop, what is lit standing until then.
///
/// **What it hands out.** The values lit, to whoever draws them (`formulaLight.marks`); the dim, the arrows and the outlines to the core
/// (`outlines`); the pill, the titles' rings and the counts of what was read past the window's edge to its overlays.
@MainActor
public final class FormulaLooking {
    unowned let editor: CanvasEditor
    /// The editor, to ask after an `await`, or as a timer fires, whether it is still there: a window closes while something is being worked out,
    /// and the call that works it out holds this until it's done.
    private(set) weak var editorIfOpen: CanvasEditor?
    let reducesMotion: @MainActor () -> Bool
    let index: FormulaIndex?
    let light: FormulaLight?

    /// What is looked at, worked out or not yet.
    public private(set) var look: FormulaLook?
    /// What is lit: the last look that was worked out, which stands until the next is.
    private(set) var landed: Landed?
    /// The pill of an answer whose formula is being written over it, as it stood.
    var heldPill: FormulaPillPlace?
    /// The name stepped to with the keys: 0 is the whole formula.
    private var stepped = 0
    /// What the pointer rests on and is waiting to light.
    private var candidate: FormulaCell?
    private var prefetched: Prefetched?
    /// The value under the pointer that was let go of by something else than the pointer leaving it: not lit again until it has.
    private var dismissed: FormulaCell?
    /// Where the pointer was as it pressed a count, which goes from under it with the view: what is lit holds until it moves.
    private var pressedAt: CGPoint?
    private var last: Sample?

    private var turn: ScheduledTask?
    private var resting: ScheduledTask?
    private var releasing: ScheduledTask?
    private var settling: ScheduledTask?
    private var working: Task<Void, Never>?
    /// Something changed while a look was being worked out, which may have read what was there before.
    private var changedWhileWorking = false

    /// What shows: composed when an answer lands, and faded between.
    var shown = Shown()
    /// What the core draws once nothing fades, kept until what is lit changes.
    var steady: Outlines?
    var fade: Fade?
    /// What shows at one moment of the fade.
    var faded: (progress: CGFloat, shown: Shown)?
    var frame: ScheduledTask?
    /// How many looks have landed: what the pill and the counts are kept against.
    var landedCount = 0
    /// The side the pill stood on, which it keeps, and when it opened.
    var stood: FormulaPillInfo.Side?
    var openedAt: Duration?
    var kept: Kept?
    var laidOut: (landed: Int, width: CGFloat, layout: PillLayout)?
    var readCards: ReadCards?

    /// What a look came to: the reach and what is said of it, kept for the look it was worked out for.
    struct Landed {
        let look: FormulaLook
        let reach: FormulaReach
        let pill: PillContent?
        /// What VoiceOver says of it, for one by the keys.
        let said: String
    }

    /// A look worked out while the pointer still rests, so it is lit in the turn the rest ends.
    private struct Prefetched {
        let look: FormulaLook
        let task: Task<Landed?, Never>
        var landed: Landed?
        var isDone = false
        /// Something changed since it was begun, which it may have read as it was before.
        var hasChanged = false
    }

    init(editor: CanvasEditor, reducesMotion: @escaping @MainActor () -> Bool) {
        self.editor = editor
        editorIfOpen = editor
        self.reducesMotion = reducesMotion
        index = editor.formulas
        light = editor.formulaLight
        last = watch()
        light?.steps = { [weak self] offset in self?.step(by: offset) ?? false }
        light?.presses = { [weak self] cell in self?.press(cell) ?? false }
        light?.pillSays = { [weak self] cell in self?.pillWords(of: cell) }
        light?.pillPlace = { [weak self] shape in self?.pillPlace(on: shape) }
        light?.opensPill = { [weak self] cell, closed in self?.openPill(of: cell, closed: closed) ?? false }
        index?.onChange { [weak self] change in self?.answersDidChange(change) }
    }

    // MARK: What the pointer and the keys are on

    /// Everything that decides what is looked at, as one value.
    private struct Sample {
        var keys: FormulaCell?
        var spot: FormulaCell?
        var spotOn: ShapeID?
        var hovered: ShapeID?
        var button: FacesButton?
        var chipsOf: ShapeID?
        var isUnderway: Bool
        var isEditing: Bool
    }

    private func watch() -> Sample {
        withObservationTracking {
            Sample(keys: Self.answer(of: editor.focusedPart) ?? light?.focused,
                   spot: editor.hoveredSpot?.id.base as? FormulaCell,
                   spotOn: editor.hoveredSpot?.shape,
                   hovered: editor.hovered,
                   button: editor.hoveredButton?.base as? FacesButton,
                   chipsOf: (editor.hoveredButton?.base as? AdornmentButton)?.shape,
                   isUnderway: editor.session != nil,
                   isEditing: editor.editingShapeID != nil)
        } onChange: { [weak self] in
            MainActor.assumeIsolated { self?.lookAgainSoon() }
        }
    }

    /// The answer a focused part is, or the answer whose pill it is.
    private static func answer(of part: ShapePart?) -> FormulaCell? {
        (part?.id.base as? FormulaCell) ?? (part?.id.base as? FormulaPillStop)?.answer
    }

    func lookAgainSoon() {
        guard turn == nil else { return }
        turn = editor.scheduler.schedule(after: .zero) { [weak self] in
            guard let self, editorIfOpen != nil else { return }
            turn = nil
            lookAgain()
        }
    }

    /// Reads what the pointer and the keys are on and does what that asks of what is lit.
    private func lookAgain() {
        let now = watch(), before = last
        last = now
        // A formula being written is what is lit: where the pointer rests or the keys are asks nothing of it.
        if look?.origin == .writing { return }
        // The pill held for the formula written over it is the keys' stop only while they are on its answer: elsewhere it is no stop.
        if let held = heldPill, light?.writing == nil, now.keys != held.answer { heldPill = nil }
        if let dismissed, now.spot != dismissed, !isPointer(on: dismissed) { self.dismissed = nil }
        // A press or a drag lets go, but a press on one of its own buttons (the loop's pill, a count) is what it is lit for.
        if now.isUnderway, now.button == nil { return dismiss(now.spot ?? before?.spot) }
        if let cell = now.keys {
            // The pointer that lies still under the keys lights nothing as they leave.
            dismissed = now.spot
            cancelResting()
            cancelReleasing()
            if look?.cell != cell || look?.origin != .keys { light(FormulaLook(cell, by: .keys)) }
            return
        }
        if look?.origin == .keys { unlight() }
        if now.isEditing, before?.isEditing != true { return dismiss(now.spot ?? before?.spot) }
        if let spot = now.spot, spot != dismissed, isLightable(spot) {
            cancelReleasing()
            rest(on: spot)
        } else {
            cancelResting()
            holdOrRelease(now)
        }
    }

    /// The pointer is on a value: lit once it has rested there, or, where it is the one that is lit, the whole of it.
    private func rest(on spot: FormulaCell) {
        if look?.cell == spot {
            cancelResting()
            if look?.only != nil { ask(about: FormulaLook(spot, by: .pointer)) }
            return
        }
        guard candidate != spot else { return }
        cancelResting()
        candidate = spot
        let next = FormulaLook(spot, by: .pointer)
        prefetch(next)
        resting = editor.scheduler.schedule(after: FacesStyle.rest) { [weak self] in
            guard let self, editorIfOpen != nil else { return }
            resting = nil
            candidate = nil
            light(next)
        }
    }

    /// The pointer is on no value to light: what is lit holds while it is on the shape that is about or its rows being edited, its chips and its pill, so that
    /// the pointer can reach the formula the pill says, and lets go a moment after it has left them.
    private func holdOrRelease(_ now: Sample) {
        guard let look, look.origin == .pointer else { return }
        let onShape = (now.hovered == look.cell.shape || now.spotOn == look.cell.shape) && !editor.drawsSkeletons
        guard onShape || now.chipsOf == look.cell.shape || now.button != nil else {
            if releasing == nil { releaseSoon() }
            return
        }
        cancelReleasing()
        let name: Range<Int>? = if case .name(let range)? = now.button { range } else { nil }
        if name != look.only { ask(about: FormulaLook(look.cell, by: .pointer, only: name)) }
    }

    private func releaseSoon() {
        releasing = editor.scheduler.schedule(after: FacesStyle.release) { [weak self] in
            guard let self, editorIfOpen != nil else { return }
            releasing = nil
            if let pressedAt, editor.pointerOverCanvas == pressedAt { releaseSoon() } else { unlight() }
        }
    }

    /// Whether there is something to light for a value: a formula's answer, or a giver's formula.
    private func isLightable(_ cell: FormulaCell) -> Bool {
        switch cell.content {
        case .value: index?.answer(of: cell.shape, cell.slot) != nil
        case .formula: true
        case .name, .covered, .overs, .new, .field: false
        }
    }

    /// Whether the pointer is where a value stands.
    private func isPointer(on cell: FormulaCell) -> Bool {
        guard let point = editor.pointerOverCanvas, let place = editor.formulaPlace(of: cell) else { return false }
        return place.contains(editor.camera.toWorld(point))
    }

    private func cancelResting() {
        resting?.cancel()
        resting = nil
        candidate = nil
        prefetched?.task.cancel()
        prefetched = nil
    }

    private func cancelReleasing() {
        releasing?.cancel()
        releasing = nil
    }

    /// Lets go of what is lit and what is about to be, and leaves the value the pointer is on alone until it has been off it.
    private func dismiss(_ spot: FormulaCell?) {
        if let spot { dismissed = spot }
        cancelResting()
        cancelReleasing()
        unlight()
    }

    /// Escape lets go of what the pointer's rest lit, and that uses the key up. What the keys have goes with the focus.
    private func escape() -> Bool {
        guard look?.origin == .pointer else { return false }
        dismiss(last?.spot)
        return true
    }

    // MARK: Lighting and letting go

    private func prefetch(_ next: FormulaLook) {
        prefetched = Prefetched(look: next, task: Task { [weak self] in
            let landed = await self?.work(next)
            if !Task.isCancelled, let self, prefetched?.look == next {
                prefetched?.landed = landed
                prefetched?.isDone = true
            }
            return landed
        })
    }

    private func light(_ next: FormulaLook) {
        guard isLightable(next.cell) else { return unlight() }
        stepped = 0
        ask(about: next)
    }

    /// Works the look out and shows it as it lands; what is lit stays until then. One that is worked out already, or being so, is taken as it is:
    /// what is worked out for another value, which the pointer rests on meanwhile, is let be.
    private func ask(about next: FormulaLook) {
        look = next
        working?.cancel()
        working = nil
        let ready = prefetched?.look == next ? prefetched : nil
        if ready != nil { prefetched = nil }
        changedWhileWorking = ready?.hasChanged ?? false
        if let landed = ready?.landed { return took(landed) }
        let task = ready?.task ?? Task { [weak self] in await self?.work(next) }
        working = Task { [weak self] in
            let result = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
            guard !Task.isCancelled, let self, editorIfOpen != nil else { return }
            working = nil
            // Nothing to show: what it was about has gone, or has no answer any more.
            if let result { took(result) } else { unlight() }
        }
    }

    /// The look is worked out for the shapes now: what was lit fades to it, the pill says it.
    private func took(_ next: Landed) {
        let before = landed?.look
        landed = next
        landedCount += 1
        if before?.cell != next.look.cell {
            stood = nil
            openedAt = editor.scheduler.now
        }
        show(compose(next))
        holdSpot(next.look.origin == .pointer ? next.look.cell : nil)
        if next.look.origin == .keys, before != next.look, !next.said.isEmpty { editor.announce(next.said) }
        editor.canvasButtonsDidChange()
        editor.shapeSpotsDidChange()
        if changedWhileWorking { refreshSoon() }
    }

    /// The value lit by the pointer has the hover of its shape. While a formula is written the hover is the field's (`WritingSpot`).
    private func holdSpot(_ cell: FormulaCell?) {
        guard !(editor.heldSpot?.id.base is WritingSpot) else { return }
        editor.heldSpot = cell.map { ShapeSpot($0, on: $0.shape) }
    }

    /// Lets go: the pill goes, and the dim and the lines fade, or go at once where the board they were on has gone.
    private func unlight(atOnce: Bool = false) {
        working?.cancel()
        working = nil
        settling?.cancel()
        settling = nil
        pressedAt = nil
        guard look != nil || landed != nil else { return }
        look = nil
        landed = nil
        landedCount += 1
        stepped = 0
        openedAt = nil
        stood = nil
        show(Shown(), atOnce: atOnce)
        holdSpot(nil)
        editor.canvasButtonsDidChange()
        editor.shapeSpotsDidChange()
    }

    // MARK: A formula being written

    /// Lights what a formula being written reads on the shape it is tried on; nil lets go of it. Worked out by the engine off the main
    /// actor and shown as it lands, what is lit standing until then, so no letter waits for it.
    public func tryOut(_ trial: FormulaTrial?) {
        guard let trial else {
            if look?.origin == .writing { unlight() }
            return
        }
        let next = FormulaLook(trial)
        guard look != next else { return }
        cancelResting()
        cancelReleasing()
        if look?.origin != .writing { stepped = 0 }
        ask(about: next)
    }

    /// Returns once nothing is being worked out: what a test waits out.
    public func landed() async {
        while let working { await working.value }
    }

    /// Whether something is being worked out.
    public var isWorking: Bool { working != nil || prefetched.map { !$0.isDone } ?? false }

    // MARK: Things that move while it is lit

    /// Answers landed: what is lit may have come from them, and one that is looked at may have had none.
    private func answersDidChange(_ change: FormulaAnswersChange) {
        guard !change.slots.isEmpty else { return }
        changed()
        // Where a value has its first answer, or its last has gone, the pointer is on something else than it was.
        editor.shapeSpotsDidChange()
        if let cell = last?.keys ?? last?.spot, cell != look?.cell, change.slots[cell.shape]?.contains(cell.slot) == true { lookAgainSoon() }
    }

    /// What is lit, or is being worked out, may have read what there was before.
    private func changed() {
        if working != nil { changedWhileWorking = true }
        prefetched?.hasChanged = true
        if look != nil { refreshSoon() }
    }

    /// Works what is looked at out again once the changes have stopped, in place.
    private func refreshSoon() {
        settling?.cancel()
        settling = editor.scheduler.schedule(after: FacesStyle.settle) { [weak self] in
            guard let self, editorIfOpen != nil else { return }
            settling = nil
            if let look { ask(about: look) }
        }
    }

    private func documentChanged(_ changes: ChangeSet) {
        if changes.replacedDocument {
            cancelResting()
            cancelReleasing()
            return unlight(atOnce: true)
        }
        if let look, changes.removed.contains(look.cell.shape) { return unlight(atOnce: true) }
        changed()
    }

    private func boardChanged() {
        cancelResting()
        cancelReleasing()
        unlight(atOnce: true)
    }

    // MARK: Keys and presses

    /// ← and → on an answer that has the keyboard: from the whole formula to each name it reads in order, one at a time, and no further
    /// than the ends, where the key goes on. Only where the formula has more than one name.
    private func step(by offset: Int) -> Bool {
        guard let look, look.origin == .keys, landed?.look.cell == look.cell, let names = landed?.pill?.names, !names.isEmpty else { return false }
        let next = stepped + offset
        guard (0...names.count).contains(next) else { return false }
        stepped = next
        ask(about: FormulaLook(look.cell, by: .keys, only: next == 0 ? nil : names[next - 1]))
        return true
    }

    /// Return on an answer that has the keyboard: for a loop, selects the arrow that closes it, ready for Delete. False where it does nothing.
    private func press(_ cell: FormulaCell) -> Bool {
        guard look?.origin == .keys, look?.cell == cell, landed?.look.cell == cell else { return false }
        return selectClosingArrow()
    }

    /// Selects the arrow that closes the loop that is lit, a note being edited closed first, so that Delete takes the arrow; false where
    /// there is none.
    @discardableResult
    func selectClosingArrow() -> Bool {
        guard let arrow = landed?.pill?.closing, editor.document[arrow] != nil else { return false }
        editor.endEditing()
        guard editor.document[arrow] != nil else { return false }
        editor.selection = arrow
        return true
    }

    /// Brings what was read, and what it was read for, into view, the pointer's light held though the view moves from under it.
    func bringIntoView() {
        let ids = wholeView
        guard !ids.isEmpty else { return }
        if look?.origin == .pointer { pressedAt = editor.pointerOverCanvas }
        if let start = editor.navigationStart {
            editor.navigate(from: start) { editor.revealIfOffscreen(ids) }
        } else {
            editor.revealIfOffscreen(ids)
        }
    }
}

extension FormulaLooking: EditorService {
    public func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) { documentChanged(changes) }
    public func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) { boardChanged() }
    public func drawsSkeletonsDidChange(in editor: CanvasEditor) { lookAgainSoon() }
    public func cancelWasPressed(in editor: CanvasEditor) -> Bool { escape() }
}

extension CanvasEditor {
    /// What is lit for the answer rested on; nil without `FormulaFacesPlugin`.
    public var formulaFaces: FormulaLooking? { service(FormulaLooking.self) }
}
