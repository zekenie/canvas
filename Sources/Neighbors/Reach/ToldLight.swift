import Canvas
import CoreGraphics
import Queries
import Selection
import Topology

/// The told light (`ReachState.light`): the reach's third source, beside the hover and the pin. What is its own is the question, where
/// it is drawn on the board shown and how far its pulse has come; the walk, the landing, the rings and their colors are the reach's.
/// It is kept apart from what the pointer and the pin keep, so neither changes the other, and `ReachState.outlines` picks which shows.
@MainActor
final class ToldLight {
    private unowned let editor: CanvasEditor
    private unowned let reach: ReachState

    /// What is on; nil while nothing is, a light on its way out included.
    private(set) var question: ToldReach?
    /// Where it is drawn on the board shown; nil until it lands.
    private(set) var landing: ReachLanding?
    private(set) var shown = Outlines()
    private var step = 0
    private var pulseBegun = false

    private var asking: Task<Void, Never>?
    private(set) var placing: Task<Void, Never>?
    private var pulsing: ScheduledTask?
    private var settling: ScheduledTask?
    private var releasing: ScheduledTask?
    private var changedWhileAsking = false
    private var landed: @MainActor ([ToldReach.Elsewhere]) -> Void = { _ in }

    init(editor: CanvasEditor, reach: ReachState) {
        self.editor = editor
        self.reach = reach
    }

    var isBusy: Bool { asking != nil || placing != nil }

    /// Whether it has the canvas: from when it lands until the last of it has gone.
    var covers: Bool { question != nil && landing != nil || shown != Outlines() }

    func landed() async {
        while asking != nil || placing != nil {
            if let asking { await asking.value }
            if let placing { await placing.value }
        }
    }

    func light(_ told: ToldReach, landed: @escaping @MainActor ([ToldReach.Elsewhere]) -> Void) {
        cancel()
        question = told
        self.landed = landed
        landing = nil
        step = 0
        pulseBegun = false
        place()
        // Asked before a commit: what it found may be older than the file.
        if told.revision != editor.revision { askSoon() }
    }

    func darken() {
        guard question != nil else { return }
        cancel()
        question = nil
        landing = nil
        landed = { _ in }
        guard shown != Outlines() else { return }
        releasing = editor.scheduler.schedule(after: ReachStyle.release) { [weak self] in
            self?.releasing = nil
            self?.show(Outlines())
        }
    }

    private func cancel() {
        asking?.cancel()
        placing?.cancel()
        for task in [pulsing, settling, releasing] { task?.cancel() }
        asking = nil
        placing = nil
        pulsing = nil
        settling = nil
        releasing = nil
        changedWhileAsking = false
    }

    // MARK: Landing

    /// Lands what was found on the board shown, off the main actor, by the reach's own landing. As a pin's, what stands for things is
    /// lit where the subjects are elsewhere, and what stands for them never is.
    private func place() {
        guard let question, let first = question.subjects.first else {
            placing = nil
            return
        }
        placing?.cancel()
        let file = editor.file, board = editor.board, drawnBy = editor.shapesDrawnByOthers, topology = editor.topology?.snapshot()
        let away = question.subjects.filter { file.board(containing: $0.shape) != board }
        // What stands for the subjects goes in with them, so none of it is lit: the cards that hold them, and their references.
        let cards = away.compactMap { file.shape(on: board, holding: $0.shape) }
        let references = away.flatMap { subject in
            (topology?.standIns(for: subject.shape) ?? []).filter { reference in
                let row = topology?.directPart(of: reference)
                return file.board(containing: reference) == board && (row == nil || subject.part == nil || row == subject.part)
            }
        }
        let others = (question.subjects.dropFirst().map(\.shape) + cards + references)[...]
        let found = reach.lights.indices.map { index in question.answers[index].map { ReachFound(told: $0) } }
        let keys = [Modifiers](repeating: [], count: found.count), ground = (file, board, drawnBy, away.count == question.subjects.count ? topology : nil)
        placing = Task { [weak self] in
            async let elsewhere = question.elsewhere(from: board, in: file, topology)
            let landing = await ReachState.land(found, keys: keys, subject: first, with: others, seenAs: [], on: ground, keepsHops: true)
            let rest = await elsewhere
            guard !Task.isCancelled else { return }
            self?.took(landing, rest)
        }
    }

    private func took(_ landing: ReachLanding, _ elsewhere: [ToldReach.Elsewhere]) {
        placing = nil
        self.landing = landing
        if !pulseBegun {
            pulseBegun = true
            if !ReachStyle.pulses || reach.settings.reducesMotion() {
                step = ReachStyle.settledStep
            } else {
                stepPulse()
            }
        }
        compose()
        landed(elsewhere)
        if changedWhileAsking, asking == nil { askSoon() }
    }

    private func stepPulse() {
        pulsing = editor.scheduler.schedule(after: ReachStyle.pulseStep) { [weak self] in
            guard let self else { return }
            pulsing = nil
            step += 1
            compose()
            if step < ReachStyle.settledStep { stepPulse() }
        }
    }

    /// What a drawn line is judged by while the told light shows.
    func levels(by lights: [NeighborLight]) -> LineLevels? {
        landing.map { LineLevels($0, keys: [], step: step, lights: lights) }
    }

    private func compose() {
        guard let landing else { return }
        // Whatever is hovered isn't what it is of.
        show(Outlines(tinted: reach.tinted(landing.shown[[]], step: step), outlinesSubject: true))
    }

    private func show(_ next: Outlines) {
        guard next != shown else { return }
        shown = next
        editor.setNeedsDisplay()
    }

    // MARK: What changes

    func edgesChanged(_ change: TopologyChange) {
        guard let question else { return }
        if isBusy { changedWhileAsking = true }
        if !change.touched.isDisjoint(with: question.subjects.map(\.shape)) || !change.touched.isDisjoint(with: question.matched) { askSoon() }
    }

    func documentDidChange(_ changes: ChangeSet) {
        guard let question else { return }
        if reach.needsAnswer(changes, about: question.subjects.map(\.shape), after: [landing].compactMap { $0 }) { askSoon() }
    }

    /// A subject deleted goes from the question, as a pin's does; with none left the light goes, at once.
    func documentDidSettle(_ changes: ChangeSet) {
        guard let question,
              changes.replacedDocument || !changes.removed.isEmpty || !changes.elsewhere.isEmpty || !changes.boardsReached.isEmpty else { return }
        let left = question.subjects.filter { editor.shape(inFile: $0.shape) != nil }
        guard left.count < question.subjects.count else { return }
        guard !left.isEmpty else {
            cancel()
            self.question = nil
            landing = nil
            landed = { _ in }
            return show(Outlines())
        }
        self.question = question.asked(of: left)
        askSoon()
    }

    func shapesDidChangeLayout(_ ids: Set<ShapeID>) {
        if let question, !ids.isDisjoint(with: question.matched) { askSoon() }
    }

    /// Another board: what was landed was for the one left.
    func boardDidChange() {
        placing?.cancel()
        placing = nil
        releasing?.cancel()
        releasing = nil
        landing = nil
        show(Outlines())
    }

    /// Still on, it is lit where it stands here, whole: nothing new was asked for.
    func boardDidSettle() {
        guard question != nil else { return }
        pulsing?.cancel()
        pulsing = nil
        pulseBegun = true
        step = ReachStyle.settledStep
        place()
    }

    private func askSoon() {
        settling?.cancel()
        settling = editor.scheduler.schedule(after: ReachStyle.settle) { [weak self] in
            self?.settling = nil
            self?.ask()
        }
    }

    /// The same question again. One the engine refuses leaves what is lit.
    private func ask() {
        guard let question else { return }
        asking?.cancel()
        changedWhileAsking = false
        let answering = try? reach.asking(of: question.subjects, downstream: question.downstream, upstream: question.upstream)
        asking = Task { [weak self] in
            let answer = try? await answering?()
            guard !Task.isCancelled, let self else { return }
            asking = nil
            if let answer {
                self.question = answer
                place()
            }
            if changedWhileAsking, placing == nil { askSoon() }
        }
    }
}
