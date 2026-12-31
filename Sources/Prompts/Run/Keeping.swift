import AppKit
import Canvas
import Connections
import ContextMenus
import Geometry
import Keyboard
import Mentions
import Observation
import Selection
import Titles

// Keeping an answer. It's dragged by its dot, or said by name: let go on the board it's a new text card, on a text card or a page it's added at
// the end, on another prompt that prompt sends it. With ⌥ held as it's let go, or said of the thread, what's copied is every turn. The arrow only
// says where the words came from, so the words are copied once, as the connection is made (`ConnectionMade`), in the step that drew it.

extension CanvasCommand {
    public static let turnPrompt: CanvasCommand = "turnPrompt"
    public static let stopRun: CanvasCommand = "stopRun"
    public static let keepAsNote: CanvasCommand = "keepAnswerAsNote"
    public static let keepThreadAsNote: CanvasCommand = "keepThreadAsNote"
    public static let copyAnswer: CanvasCommand = "copyAnswer"
}

extension PromptRunner {
    // MARK: Keep as Note

    /// A new text card of the answer, or of the thread, beside the prompt, with an arrow from it. Nothing where no kind makes one.
    func keepingMaking() -> ConnectMaking? {
        guard let kind = editor.registry.newTextCardKind, let placement = editor.registry.placement(for: kind) else { return nil }
        let title = keepsThread ? AnswerStyle.keepThreadAsNote : AnswerStyle.keepAsNote
        return ConnectMaking(title: title, symbol: "note.text", step: title, made: .shape(placement, at: nil), isMadeAtOnce: true)
    }

    /// Whether what's being kept is the whole thread: as it was said by name, else as ⌥ is held where a drag is let go.
    private var keepsThread: Bool { keepingThread ?? editor.effectiveModifiers.contains(.option) }

    func canKeepAsNote(_ prompt: ShapeID, _ turn: PartID?) -> Bool {
        answer(of: prompt, to: turn) != nil && !editor.isBoardReadOnly && editor.document[prompt] != nil && keepingMaking() != nil
    }

    /// Said by name, so ⌥ has no say: the answer of a turn, or every turn with the arrow from its last answer.
    func keepAsNote(_ prompt: ShapeID, _ turn: PartID?, thread: Bool = false) {
        keepingThread = thread
        defer { keepingThread = nil }
        guard let making = keepingMaking(), let answer = answer(of: prompt, to: turn) else { return }
        _ = editor.make(making, from: ConnectEnd(prompt, part: answer.turn))
    }

    /// Every turn of the side that's looked at, as it's kept: yours quoted as the card shows it, then its answer as it is, a blank line between. A pill
    /// stays a pill while its card is called what it was; renamed since, the words say the name it had.
    private func thread(of prompt: ShapeID) -> MentionText {
        var runs: [MentionRun] = []
        let turns = shown(prompt)?.turns ?? []
        // One of several threads opened: each blank says what that run had in it.
        let thread = ThreadRuns(turns.map { self.runs(of: $0.id, on: prompt) }, picked: editor.promptBoard?.aimed(at: prompt).picked)
        for index in thread.visible {
            let turn = turns[index]
            runs.append(.text(runs.isEmpty ? "> " : "\n\n> "))
            let read = thread.picked == nil ? nil : thread.reads[index].flatMap { thread.runs[index].indices.contains($0) ? thread.runs[index][$0] : nil }
            runs += editor.said(turn, filled: read?.filled ?? [:]).runs.map { run in
                switch run {
                case .text(let words): .text(words.replacingOccurrences(of: "\n", with: "\n> "))
                case .mention(let target, let held):
                    target.part == nil && !turn.heard.isEmpty && editor.mentions?.resolve(target.shape).appearance.map({ $0.promptName != held }) == true ? .text(held) : run
                }
            }
            if let answer = answer(of: prompt, to: turn.id) { runs.append(.text("\n\n" + answer.text)) }
        }
        return MentionText(runs)
    }

    // MARK: A connection made

    /// Copies an answer, or the thread, into what its arrow was just drawn to.
    func kept(through connection: ShapeID) -> ConnectionAnswer {
        let registry = editor.registry
        guard let ends = editor.document[connection].flatMap(registry.connectionEnds), editor.document[ends.from]?.kind == PromptCard.kind,
              let answer = answer(of: ends.from, to: editor.document[connection].flatMap { turn(at: $0) })?.text, let target = editor.document[ends.to] else { return .nothing }
        let isPage = target.typed(as: SkillFile.self)?.props.isPage == true, isPrompt = target.kind == PromptCard.kind
        guard isPage || isPrompt || registry.isTextCard(target.kind) else { return .nothing }
        let label = editor.shape(inFile: ends.from).flatMap(registry.title(of:)) ?? PromptCardStyle.label
        let words = keepsThread ? thread(of: ends.from) : MentionText([.text(answer)])
        var isIn = false
        if editor.isReadOnly(ends.to) {
            editor.refuseChanges(to: [ends.to])
        } else {
            editor.transact { transaction in
                if isPage {
                    // A page is plain words: a pill there is what it says now, by the name a prompt has for it. One that was renamed since
                    // its turn was asked is words already.
                    isIn = transaction.append(words.said(words.pillNames(editor.mentions)), toPage: ends.to)
                } else if isPrompt {
                    let pinned = pinned(through: connection, from: ends.from)
                    isIn = transaction.put(ends.from, called: label, in: ends.to, answer: pinned?.turn, run: pinned?.run)
                } else {
                    let before = transaction.document[ends.to]
                    // A blank line between what the note says and the answer, as a page gets one.
                    let says = before.flatMap(registry.words(of:))?.isBlank == false
                    transaction.update(ends.to) { registry.append(MentionText((says ? [.text("\n")] : []) + words.runs), to: &$0) }
                    isIn = transaction.document[ends.to] != before
                }
            }
        }
        if !isIn { editor.transact { $0.takeBack([connection]) } }
        return .settled
    }

    /// The turn whose answer an arrow starts at.
    private func turn(at connection: AnyShapeRecord) -> PartID? { editor.registry.connectionParts(of: connection).from }

    /// Which answer an arrow's dot was at, where that isn't the latest: the last turn's dot says the latest, whatever it comes to say.
    private func pinned(through connection: ShapeID, from prompt: ShapeID) -> (turn: PartID, run: Int?)? {
        guard let turn = editor.document[connection].flatMap({ self.turn(at: $0) }), turn != card(prompt)?.turns.last?.id else { return nil }
        return (turn, runs(of: turn, on: prompt).count > 1 ? read(of: turn, on: prompt) : nil)
    }

    // MARK: Copy Answer

    func copy(_ prompt: ShapeID, _ turn: PartID?, to pasteboard: NSPasteboard) {
        guard let words = answer(of: prompt, to: turn)?.text else { return }
        pasteboard.clearContents()
        pasteboard.setString(words, forType: .string)
    }

    // MARK: What a drag will do

    /// A connection just put down with one end, at an answered prompt: what a drag from its dot begins with.
    public func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard !changes.added.isEmpty, let connector = editor.registry.connectorKind else { return }
        for id in changes.added {
            guard let record = editor.document[id], record.kind == connector else { continue }
            let bound = record.boundShapes(in: editor.shapeContext)
            guard bound.count == 1, let prompt = bound.first, editor.document[prompt]?.kind == PromptCard.kind, answer(of: prompt) != nil else { continue }
            dragged = (id, prompt)
            watchKeys()
        }
    }

    /// ⌥ pressed or let go with the pointer still changes what the drag says: drawn again, for as long as the drag is under way.
    private func watchKeys() {
        guard !isWatchingKeys else { return }
        isWatchingKeys = true
        withObservationTracking {
            _ = editor.modifiersHeld
        } onChange: { [weak self] in
            MainActor.assumeIsolated {
                _ = self?.editor.scheduler.schedule(after: .zero) { [weak self] in
                    guard let self else { return }
                    isWatchingKeys = false
                    guard let dragged, editor.session?.touching.contains(dragged.connection) == true else { return }
                    editor.setNeedsDisplay()
                    watchKeys()
                }
            }
        }
    }

    /// What letting go here would do with the answer; nil for nothing.
    public var dragSays: String? {
        // Only while the drag that's under way is still moving it: once let go, it's nobody's.
        guard let drag = dragged, editor.session?.touching.contains(drag.connection) == true, let record = editor.document[drag.connection] else { return nil }
        let pointer = editor.pointerWorldLocation, isThread = editor.modifiersHeld.contains(.option)
        guard let id = record.boundShapes(in: editor.shapeContext).first(where: { $0 != drag.prompt }), let target = editor.document[id] else {
            return editor.shapeContext.frame(of: drag.prompt).map { $0.contains(pointer) } == false ? isThread ? AnswerStyle.keepThreadCaption : AnswerStyle.keepCaption : nil
        }
        guard !editor.isReadOnly(id) else { return nil }
        if let file = target.typed(as: SkillFile.self) {
            let name = editor.registry.title(of: target) ?? SkillFileStyle.placeholder
            return file.props.isPage ? isThread ? AnswerStyle.addThreadTo(name) : AnswerStyle.addTo(name) : nil
        }
        if target.kind == PromptCard.kind { return AnswerStyle.useInPrompt }
        return editor.registry.isTextCard(target.kind) ? isThread ? AnswerStyle.addThreadToNote : AnswerStyle.addToNote : nil
    }
}

/// What a drag from an answer will do, by the pointer.
struct AnswerOverlay: CanvasOverlay {
    var space: OverlaySpace { .view }

    func draw(in context: OverlayContext) {
        let editor = context.editor
        guard let runner = editor.promptRunner, let words = runner.dragSays else { return }
        let pointer = editor.camera.toView(editor.pointerWorldLocation)
        CardPiece.caption(words).draw(at: CGPoint(x: (pointer.x + PromptStyle.pointerGap.width).rounded(), y: (pointer.y + PromptStyle.pointerGap.height).rounded()))
    }
}

extension PluginRegistrar {
    /// The dot, the drag, the keys and the menu.
    mutating func keeping() {
        // Its dot shows wherever a finished answer does: the only sign that the answer can be dragged out.
        joinsAnything(PromptCard.self, sides: [.right], atParts: true) { prompt, editor in editor.promptRunner?.canDragAnswer(prompt) == true }
        connectMakings(PromptCard.self) { words, source, editor in
            // Found by its own words too: `keep` lists it.
            let called = AnswerStyle.keepAsNote.lowercased().split(separator: " ")
            guard words.lowercased().split(separator: " ").allSatisfy({ typed in called.contains { $0.hasPrefix(typed) } }),
                  let runner = editor.promptRunner, runner.answer(of: source.shape, to: source.part) != nil else { return [] }
            return runner.keepingMaking().map { [$0] } ?? []
        }
        connectionMade { connection, editor in editor.promptRunner?.kept(through: connection) ?? .nothing }
        overlay(AnswerOverlay())

        func runner(_ subject: CommandSubject) -> PromptRunner? { subject.editor.promptRunner }
        func prompts(_ subject: CommandSubject) -> [ShapeID] { subject.shapes.filter { subject.editor.document[$0]?.kind == PromptCard.kind } }
        /// The answer it's about: of the turn the keys are on or the menu was opened over, else the last.
        func answered(_ subject: CommandSubject) -> (prompt: ShapeID, turn: PartID?)? {
            let prompts = prompts(subject), turn = subject.turn?.place.turn
            return prompts.count == 1 && runner(subject)?.answer(of: prompts[0], to: turn) != nil ? (prompts[0], turn) : nil
        }
        command(.turnPrompt, title: ThreadStyle.turnOver, shortcut: KeyChord("o"), runs: .whenIdle, isEnabled: { !prompts($0).isEmpty }) { subject in
            prompts(subject).forEach { runner(subject)?.turn($0) }
        }
        command(.stopRun, title: ThreadStyle.stop, isEnabled: { subject in prompts(subject).contains { runner(subject)?.isRunning($0) == true } }) { subject in
            prompts(subject).forEach { runner(subject)?.stop($0, at: nil) }
        }
        shortcut(KeyChord(".", .command), ThreadStyle.stop, joining: [.stopRun])
        command(.keepAsNote, title: AnswerStyle.keepAsNote, runs: .whenIdle, isEnabled: { subject in answered(subject).map { runner(subject)?.canKeepAsNote($0.prompt, $0.turn) == true } ?? false }) { subject in
            answered(subject).map { runner(subject)?.keepAsNote($0.prompt, $0.turn) }
        }
        command(.keepThreadAsNote, title: AnswerStyle.keepThreadAsNote, runs: .whenIdle, isEnabled: { subject in answered(subject).map { runner(subject)?.canKeepAsNote($0.prompt, nil) == true } ?? false }) { subject in
            answered(subject).map { runner(subject)?.keepAsNote($0.prompt, nil, thread: true) }
        }
        command(.copyAnswer, title: AnswerStyle.copyAnswer,
                isEnabled: { subject in subject.editor.pasteboard != nil && answered(subject) != nil }) { subject in
            guard let pasteboard = subject.editor.pasteboard, let (prompt, turn) = answered(subject) else { return }
            runner(subject)?.copy(prompt, turn, to: pasteboard)
        }
        contextMenu(PromptCard.self) {
            MenuItem(command: .stopRun)
            MenuItem(command: .turnPrompt)
        }
        contextMenu(PromptCard.self, overPart: PromptMetrics.isOverTurn) {
            MenuItem(command: .keepAsNote, in: TurnKeepMenuGroup.self)
            MenuItem(command: .keepThreadAsNote, in: TurnKeepMenuGroup.self)
            MenuItem(command: .copyAnswer, in: TurnKeepMenuGroup.self)
        }
    }
}
