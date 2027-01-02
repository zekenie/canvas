import AppKit
import Canvas
import LanguageModels
import Mentions
import Selection

/// Per editor: what the field's words come to. A link is the card it's of; anything else is asked of GitHub by the model (`AskFinder`). While it looks,
/// and what it has to say, are kept here and never in the file. What it finds takes the field's place, in the step that put the field down where
/// it's still being typed in, and without taking the keyboard from anything else where it isn't.
@MainActor
final class AskDesk {
    enum State: Equatable {
        case looking
        case said(AskNote)
    }

    private struct Asked {
        let words: MentionText
        var state: State
        /// The step the field's words are in.
        let mark: Int?
        var task: Task<Void, Never>?
    }

    private weak var editor: CanvasEditor?
    private let prompt: String?
    private var asked: [ShapeID: Asked] = [:]
    /// The field being typed in.
    private var open: EditContext<AskCard>?
    private var tick: ScheduledTask?
    /// How far round the spinner is, in spokes.
    private(set) var turn = 0
    private var observer: (any NSObjectProtocol)?

    /// How often the spinner moves on, a spoke at a time.
    static let beat: Duration = .milliseconds(100)
    static let looking = "Looking"

    init(editor: CanvasEditor, prompt: String?) {
        self.editor = editor
        self.prompt = prompt
        // Signed in since it said nobody was: what waited for it is asked.
        observer = NotificationCenter.default.addObserver(forName: .languageModelSignInDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.signInChanged() }
        }
    }

    isolated deinit {
        for asked in asked.values { asked.task?.cancel() }
        tick?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func state(of id: ShapeID) -> State? { asked[id]?.state }

    /// What's said under its words, if anything.
    func note(of id: ShapeID) -> AskNote? { if case .said(let note)? = asked[id]?.state { note } else { nil } }

    func began(_ context: EditContext<AskCard>) { open = context }

    /// Finds what its words mean: nothing where they say nothing, or while it's looking for those very words.
    func ask(_ id: ShapeID) {
        guard let editor, let words = editor.file.record(id)?.typed(as: AskCard.self)?.props.text, !words.isBlank, !editor.answersAtOnce else { return }
        if let asked = asked[id], asked.state == .looking, asked.words == words { return }
        asked[id]?.task?.cancel()
        let link = link(words, in: editor), finder = AskFinder(prompt: prompt, editor: editor)
        set(Asked(words: words, state: .looking, mark: editor.undoHistory.stepMark), for: id)
        editor.announce(Self.looking)
        asked[id]?.task = Task { [weak self] in
            var answer: AskAnswer?
            // Typed and no link, `sam/fix-login` reads as a repository's name, and is as often a branch's.
            let isTyped = GitHubLink(link: words.plainText()) == nil, hub = self?.editor?.gitHub?.hub
            if let link, let hub, !(await Self.isMisread(link, isTyped: isTyped, hub)) {
                answer = .card(await hub.aim(of: link, isNumber: isTyped))
            } else {
                answer = await finder.answer(to: words)
            }
            guard let self, !Task.isCancelled, self.asked[id]?.words == words, let answer else { return }
            self.take(answer, for: id)
        }
    }

    private static func isMisread(_ link: GitHubLink, isTyped: Bool, _ hub: GitHubHub) async -> Bool {
        if isTyped, case .repository(let repo) = link { await hub.isMissing(repo) } else { false }
    }

    /// Lets go of what it was looking for, or has said: its words stay.
    func stop(_ id: ShapeID) { set(nil, for: id) }

    /// The link the words are, alone: typed, a card mentioned, or a search as GitHub writes one.
    private func link(_ words: MentionText, in editor: CanvasEditor) -> GitHubLink? {
        let runs = words.runs.filter { if case .text(let text) = $0 { !text.allSatisfy(\.isWhitespace) } else { true } }
        guard runs.count == 1 else { return nil }
        switch runs[0] {
        case .text(let text): return GitHubLink(text) ?? SearchText(qualifiers: text).map(GitHubLink.search)
        case .mention(let target, _): return editor.file.record(target.shape).flatMap { GitHubLink(saidBy: $0) }
        }
    }

    private func take(_ answer: AskAnswer, for id: ShapeID) {
        guard let editor, let asked = asked[id] else { return }
        switch answer {
        case .note(let note):
            self.asked[id]?.task = nil
            var said = asked
            (said.state, said.task) = (.said(note), nil)
            set(said, for: id)
            editor.announce(note.words)
        case .card(let aim):
            guard let open, open.shapeID == id, editor.editingShapeID == id, let board = editor.file.board(containing: id) else {
                editor.service(CardLandings.self)?.land(id, as: aim, after: asked.mark, named: AskLook.step) { [weak self] in self?.stop(id) }
                return
            }
            // A stack has one card in the file: one on another board is gone to.
            if let elsewhere = editor.card(of: aim.link, besides: id), editor.document[elsewhere] == nil {
                open.update { $0.text = "" }
                open.end()
                editor.goTo([elsewhere])
                return editor.select(elsewhere, row: aim.row)
            }
            var card: ShapeID?
            open.transact { card = editor.settle(id, as: aim, in: &$0, on: board) }
            guard let card else { return stop(id) }
            editor.select(card, row: aim.row)
        }
    }

    private func set(_ new: Asked?, for id: ShapeID) {
        if new == nil { asked[id]?.task?.cancel() }
        asked[id] = new
        guard let editor else { return }
        editor.setLayoutInput(AskLook.hasNote, note(of: id) == nil ? nil : true, for: id)
        if open?.shapeID == id { field?.stateChanged() }
        editor.setNeedsDisplay()
        spin()
    }

    /// The field's view, told as what it shows under its words changes.
    weak var field: AskField?

    /// Turns the spinner while anything is looked for: nothing moves, and nothing is drawn again, once nothing is.
    private func spin() {
        guard asked.values.contains(where: { $0.state == .looking }), !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let editor else {
            tick?.cancel()
            tick = nil
            return
        }
        if tick != nil { return }
        tick = editor.scheduler.schedule(after: Self.beat) { [weak self] in
            guard let self else { return }
            self.tick = nil
            self.turn = (self.turn + 1) % AskLook.spokes
            self.editor?.setNeedsDisplay()
            self.spin()
        }
    }

    private func signInChanged() {
        for (id, asked) in asked { if case .said(let note) = asked.state, note.opensSettings { ask(id) } }
    }
}

extension AskDesk: EditorService {
    /// What was said of other words, and of a field that's gone or a card now, goes.
    func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        for id in asked.keys where changes.shapeIDs.contains(id) {
            if editor.file.record(id)?.typed(as: AskCard.self)?.props.text != asked[id]?.words { set(nil, for: id) }
        }
    }

    func editingDidEnd(_ id: ShapeID, in editor: CanvasEditor) { if open?.shapeID == id { open = nil } }
}
