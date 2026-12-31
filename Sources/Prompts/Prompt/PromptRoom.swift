import Canvas
import CoreGraphics

/// Room under a prompt's card for what makes it taller with nothing written: an answer coming in, the card turned over, something folded opened, a
/// line that says what has changed. What's below moves down as it does for a card that's written taller (`Transaction.makeRoom`), title and all: at
/// once for what the person did to the card, in a step of its own that puts how the card was looked at back too, and a few times a second for what
/// comes by itself: in the step it follows from, which is the run's for an answer, and never in one of something else done since (`follow`).
/// Nothing is pulled back up as a card gets shorter, so the room stands, and growing back into it moves nothing (`Height.spare`).
@MainActor
final class PromptRoom {
    /// How tall a card was last laid out, and how much of that no room was made for yet.
    private struct Height {
        var laid: CGFloat
        var owed: CGFloat = 0
        /// How much taller it was with the room that's under it now, which it can grow by again and move nothing.
        var spare: CGFloat = 0
        /// The step of the change that made it taller, where one did: what's owed follows from that, not from its run.
        var cause: Int?
        /// The step under way that what's owed last waited for: once it closes, the room goes under it, into the step it follows from.
        var waitedOn: Int?
    }

    private unowned let editor: CanvasEditor
    private var heights: [ShapeID: Height] = [:]
    /// The step each prompt was last run in, or the room for what that run brought: where more of it goes.
    private var runs: [ShapeID: Int] = [:]
    private var prompts = KindOnBoard(PromptCard.kind)
    /// How each card was last looked at.
    private var looks: [ShapeID: ThreadLook] = [:]
    /// The looks that changed as a part of a step, in the order of the steps, and how many of them stand: undone ones wait after them.
    private var turned: [(prompt: ShapeID, was: ThreadLook, now: ThreadLook)] = []
    private var standing = 0
    /// Under way: a step a card's look is a part of, room or none.
    private var isInStep = false
    private var timer: ScheduledTask?
    private var lastMade: Duration?
    /// A step is being put back, with its room.
    private var isRestoring = false
    private var isRehearsal = false

    init(editor: CanvasEditor) {
        self.editor = editor
        // Its cards are laid out from these: each hears a change before this does.
        _ = editor.service(PromptState.self)
        editor.promptBoard?.whenSaid { [weak self] prompt, said in
            if said == .look { self?.lookDidChange(prompt) }
        }
    }

    // MARK: Made

    /// Makes the room a card needs now, as what the person did to it is taken in: a part of the step under way, or else a step called `name`.
    /// Returns whether anything moved: one that needed no room is no step.
    @discardableResult
    func make(for prompt: ShapeID, as name: String) -> Bool {
        guard !isRestoring, !isRehearsal, editor.canTransact else { return false }
        measure(prompt)
        guard heights[prompt]?.owed ?? 0 > 0 else { return false }
        return editor.undoHistory.group(name) { push([prompt]) == true }
    }

    /// What the person did that writes a card and changes how it's looked at, as one step with the room for it: Undo puts back both.
    func step(_ name: String, on prompt: ShapeID, _ body: () -> Void) {
        editor.undoHistory.group(name) {
            isInStep = true
            body()
            isInStep = false
            make(for: prompt, as: name)
        }
        runs[prompt] = editor.undoHistory.stepMark
    }

    private func lookDidChange(_ prompt: ShapeID) {
        let was = looks[prompt] ?? ThreadLook()
        guard let look = editor.promptBoard?.look(of: prompt) else { return }
        looks[prompt] = look
        guard !isRestoring, was != look else { return }
        if isInStep { return keep(prompt, was, look) }
        let name = was.isTurned != look.isTurned ? ThreadStyle.turnOver : was.showsBefore != look.showsBefore
            ? look.showsBefore ? ThreadStyle.showBefore : ThreadStyle.showNow : ThreadStyle.open
        editor.undoHistory.group(name) { if make(for: prompt, as: name) { keep(prompt, was, look) } }
    }

    private func keep(_ prompt: ShapeID, _ was: ThreadLook, _ now: ThreadLook) {
        turned.removeSubrange(standing...)
        turned.append((prompt, was, now))
        standing += 1
    }

    /// What came by itself, some time after: into the step it follows from, its run's or the change's that brought it, where that's the newest,
    /// and else a step of its own, so that undoing something else never takes it back. Never one that would take away what there is to redo. Words
    /// typed meanwhile stay one step, over it; while it would move what's in their step, it waits.
    private func makeOwed() {
        timer = nil
        let owed = heights.filter { $0.value.owed > 0 && editor.document[$0.key] != nil }.map(\.key)
        guard !owed.isEmpty else { return }
        let history = editor.undoHistory
        guard editor.canTransact, editor.session == nil, !history.isPressHeld, !history.isKeyHolding else { return makeSoon() }
        // What's undone waits to be redone: the next thing done asks again.
        guard !history.canRedo else { return }
        lastMade = editor.scheduler.now
        editor.byItself {
            for (mark, prompts) in Dictionary(grouping: owed, by: { heights[$0]?.cause ?? runs[$0] }) {
                let theirs = mark != nil && history.stepMark == mark ? [] : history.shapesUnderWay
                let isOfRuns = prompts.filter { heights[$0]?.cause == nil }, waitedOn = prompts.compactMap { heights[$0]?.waitedOn }.max()
                var isMoved: Bool? = false
                let step = history.follow(mark, beneath: waitedOn, as: ThreadStyle.makeRoom) { isMoved = push(prompts, leaving: theirs) }
                if isMoved == true, let step { for id in isOfRuns { runs[id] = step } }
                if isMoved == nil {
                    for id in prompts { heights[id]?.waitedOn = history.stepMark }
                    makeSoon()
                }
            }
        }
    }

    /// Makes the room these cards are owed. Whether anything moved; nil, and nothing done, where it would move one of `theirs`.
    private func push(_ prompts: [ShapeID], leaving theirs: Set<ShapeID> = []) -> Bool? {
        struct Theirs: Error {}
        var isMoved = false
        do {
            try editor.transact { transaction in
                for id in prompts {
                    guard let height = heights[id], let frame = editor.shapeContext.frame(of: id) else { continue }
                    transaction.restedAs(CGRect(origin: frame.origin, size: CGSize(width: frame.width, height: frame.height - height.owed)), for: id)
                }
                transaction.makeRoom()
                guard transaction.pending.shapeIDs.isDisjoint(with: theirs) else { throw Theirs() }
                isMoved = !transaction.pending.shapeIDs.isEmpty
                for id in prompts {
                    heights[id]?.owed = 0
                    heights[id]?.cause = nil
                }
            }
        } catch {
            return nil
        }
        return isMoved
    }

    /// At once the first time, and then as long after the last as keeps it to a few times a second.
    private func makeSoon() {
        guard timer == nil, !isRehearsal, editor.scheduler.firesTimers else { return }
        let since = lastMade.map { editor.scheduler.now - $0 } ?? ThreadStyle.roomWait
        timer = editor.scheduler.schedule(after: editor.session == nil && !editor.undoHistory.isPressHeld ? max(.zero, ThreadStyle.roomWait - since) : ThreadStyle.roomWait) { [weak self] in
            self?.makeOwed()
        }
    }

    // MARK: Measured

    /// A step put back has its own room: none is owed for it, and none left over.
    private func forget(_ prompt: ShapeID) {
        heights[prompt]?.owed = 0
        heights[prompt]?.spare = 0
    }

    /// What's since been put in the room left under a card is there now: the card grows back only as far as that.
    private func giveUp(to changed: Set<ShapeID>) {
        let spare = heights.filter { $0.value.spare > 0 }.map(\.key)
        guard !spare.isEmpty else { return }
        let shapes = editor.shapeContext
        let put = changed.compactMap { id in editor.document[id].flatMap { $0.box == nil ? nil : (id, shapes.frame(of: $0)) } }
        for prompt in spare {
            guard let card = shapes.frame(of: prompt), var height = heights[prompt] else { continue }
            for case let (id, frame?) in put where id != prompt && frame.maxX > card.minX && frame.minX < card.maxX && frame.minY >= card.maxY {
                height.spare = min(height.spare, max(0, frame.minY - card.maxY - PromptStyle.roomKeptBelow))
            }
            heights[prompt] = height
        }
    }

    /// Takes in how tall a card is now. `isMade`: what grew it made the room.
    private func measure(_ prompt: ShapeID, isMade: Bool = false, cause: Int? = nil) {
        guard let record = editor.document[prompt], record.kind == PromptCard.kind, let now = editor.shapeContext.frame(of: record)?.height else { return }
        guard var height = heights[prompt] else { return heights[prompt] = Height(laid: now) }
        let growth = now - height.laid
        if growth < 0 {
            // What was still owed for it isn't; the rest of what it lost is room left standing.
            height.spare += max(0, -growth - height.owed)
            height.owed = max(0, height.owed + growth)
        } else if growth > 0 {
            let taken = min(height.spare, growth)
            height.spare -= taken
            if !isMade {
                if let cause, growth > taken { (height.cause, height.waitedOn) = (cause, nil) }
                height.owed += growth - taken
            }
        }
        height.laid = now
        heights[prompt] = height
    }
}

extension PromptRoom: EditorService {
    func rehearsalDidBegin(from _: CanvasEditor, in _: CanvasEditor) { isRehearsal = true }

    func shapesDidChangeLayout(_ ids: Set<ShapeID>, in editor: CanvasEditor) {
        guard !isRehearsal else { return }
        let held = prompts.ids(in: editor).intersection(ids), isRestoring = isRestoring
        guard !held.isEmpty else { return }
        // Laid out anew as a change is heard: what it grows by is that change's step's.
        let cause = editor.canTransact ? nil : editor.undoHistory.stepMark
        editor.onceSettled { [weak self] in
            guard let self else { return }
            for id in held {
                measure(id, isMade: isRestoring, cause: cause)
                if isRestoring { forget(id) }
            }
            if held.contains(where: { heights[$0]?.owed ?? 0 > 0 }) { makeSoon() }
        }
    }

    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        prompts.follow(changes, in: editor)
        isRestoring = changes.restoredStep
        if changes.replacedDocument { (heights, runs) = ([:], [:]) }
    }

    func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard !isRehearsal else { return }
        for id in changes.removed { heights[id] = nil }
        // What a commit wrote taller had its room made with it.
        let cards = prompts.ids(in: editor)
        for id in changes.replacedDocument || cards.isEmpty ? cards : cards.intersection(changes.changed.union(changes.added)) {
            measure(id, isMade: true)
            if changes.restoredStep { forget(id) }
        }
        giveUp(to: changes.changed.union(changes.added))
        isRestoring = false
        if heights.contains(where: { $0.value.owed > 0 }) { makeSoon() }
    }

    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        prompts.forget()
        if change.isFileReplaced { (heights, runs, looks, turned, standing) = ([:], [:], [:], [], 0) }
    }

    /// What came while another board was shown has its room as this one is again.
    func boardDidSettle(_ change: BoardChange, in editor: CanvasEditor) {
        guard !isRehearsal else { return }
        for id in prompts.ids(in: editor) { measure(id) }
        if heights.contains(where: { $0.value.owed > 0 }) { makeSoon() }
    }
}

extension PromptRoom: UndoParticipant {
    func undoSnapshot(in _: CanvasEditor) -> any Sendable { standing }

    /// Only the looks that changed in a step go back with it.
    func restoreUndoSnapshot(_ snapshot: any Sendable, in editor: CanvasEditor) {
        guard let count = snapshot as? Int, count <= turned.count else { return }
        isRestoring = true
        for one in turned[min(count, standing)..<standing].reversed() { editor.promptBoard?.say(one.was, of: one.prompt) }
        for one in turned[standing..<max(count, standing)] { editor.promptBoard?.say(one.now, of: one.prompt) }
        standing = count
        isRestoring = false
    }
}
