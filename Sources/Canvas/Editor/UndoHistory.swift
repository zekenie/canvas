import CoreGraphics

/// A service whose state goes back and forth with the steps (the selection). Its snapshot is taken
/// as a step opens (before services hear the step's first commit) and as it closes; undoing a step
/// restores the snapshot from before it, and redoing it the one from after, once services have heard
/// the change.
@MainActor
public protocol UndoParticipant: EditorService {
    func undoSnapshot(in editor: CanvasEditor) -> any Sendable
    func restoreUndoSnapshot(_ snapshot: any Sendable, in editor: CanvasEditor)
}

/// What happened to a board's history, for the host that counts the board's changes: a step
/// `began` (the board is edited), was `discarded` (it came to nothing: as it was), `closed` (it's on
/// the stack, to undo), was undone (`undid`) or redone (`redid`); or the history was `cleared` (a
/// new document). `keptOutside` is no step's: a file value Undo leaves alone was written
/// (`FileProperty.isUndone`), so the file differs from what was saved whatever is undone.
/// And no step's either: something `cameFromOutside` the file that is worth saving it for
/// (`CanvasEditor.fromOutside(worthSaving:_:)`).
@_spi(Host)
public enum UndoEvent: Sendable, Equatable {
    case began, discarded, closed, undid, redid, cleared, keptOutside, cameFromOutside
}

/// A file's undo and redo: one per editor, so one per board file, whatever board of it is shown.
/// Every commit is recorded into the step that's open, and a step is what someone thinks of as one
/// action:
///
/// - an action: a press (from the press to the release, its whole drag), a key stroke on the
///   canvas, a command (`editor.perform`), or `group`; actions nest, and the outermost is the step;
/// - an editing session (typing into a note): its view's commits, and those of the action that
///   began it (placing a note and typing into it are one step);
/// - a run of commits under one coalescing key at no action's depth (`transact(coalescing:)`: a
///   panel field typed into), until another commit, an action or `seal()`;
/// - a card's commits (`transact(coalescing: card.id)` while a card with a step name shows,
///   `CanvasEditor.showCard`), from the moment it shows until it closes, which `seal()` does not end
///   and any other commit does;
/// - otherwise, each commit.
///
/// A step that comes to nothing (a drag put back with Escape) is dropped. Opening a step clears
/// what there was to redo. Undo and redo put records back exactly, as ordinary commits services hear
/// (`editor.undo()`), below the rules transactions keep (nothing is read-only to them), and restore
/// what `UndoParticipant`s kept (the selection). A step's name is its outermost named group's, else
/// its first named transaction's (`transact("Move")`), else "Typing" for an editing step.
///
/// A step is made on one board, the one shown as it opens (`DocumentDelta.board`): showing another
/// closes it, and isn't a step itself. Undoing or redoing a step made on another board shows that
/// board first (`editor.undo()`).
@MainActor
public final class UndoHistory {
    struct Step {
        let name: String?
        /// On the board it was made on (`delta.board`).
        let delta: DocumentDelta
        let before: [ObjectIdentifier: any Sendable]
        let after: [ObjectIdentifier: any Sendable]
        /// Every commit in it was an agent's (`ChangeSet.byAgent`).
        let byAgent: Bool
        /// Which step it was while open (`stepMark`); nil for one made on a board that wasn't shown.
        var number: Int?
    }

    /// What holds the open step open.
    private enum Holder: Equatable {
        /// An action, or a press: until the outermost ends.
        case action
        /// An editing session, until it ends.
        case editing
        /// A run of commits under one key.
        case run(AnyHashable)
        /// One commit at no action's depth: closes once services have heard it.
        case single
        /// A key's action committed it, and the key may be held: its repeats are part of it, until
        /// it's let go or anything else happens.
        case held(KeyStroke)
        /// A card's commits, under its id: from the card showing until it closes.
        case kept(AnyHashable)
    }

    private struct OpenStep {
        var holder: Holder
        var builder: DocumentDelta.Builder
        var groupName: String?
        var firstName: String?
        /// What an editing session's step is called when nothing else names it (`Editable.editingStepName`).
        var editingName: String?
        var finishes = Finishes()
        /// What a later group goes on with it by (`group(_:goingOnWith:_:)`).
        var key: AnyHashable?
        /// Every commit in it so far was an agent's.
        var byAgent = true
        let before: [ObjectIdentifier: any Sendable]
        /// Which step it is, for what follows from it later (`follow(_:as:_:)`): the same however often it's gone on with.
        var number = 0
        var name: String? { groupName ?? firstName ?? (holder == .editing ? editingName ?? "Typing" : nil) }
    }

    /// What runs as a step closes, its last commits (`finishing`), in the order first asked, one a key.
    private struct Finishes {
        private var asked: [(key: AnyHashable, body: @MainActor () -> Void)] = []

        var isEmpty: Bool { asked.isEmpty }
        func holds(_ key: AnyHashable) -> Bool { asked.contains { $0.key == key } }

        mutating func ask(_ key: AnyHashable, _ body: @escaping @MainActor () -> Void) {
            if let index = asked.firstIndex(where: { $0.key == key }) { asked[index].body = body } else { asked.append((key, body)) }
        }

        /// What is asked, taken out of it.
        mutating func take() -> [@MainActor () -> Void] {
            defer { asked = [] }
            return asked.map(\.body)
        }
    }

    /// Runs what a step finishes with, and what its commits ask for in turn (a service that hears one of them), a few times round at most.
    private func runFinishes(_ take: () -> [@MainActor () -> Void]) {
        for _ in 0..<4 {
            let bodies = take()
            if bodies.isEmpty { return }
            for body in bodies { body() }
        }
        _ = take()
    }

    /// A commit on a board that isn't shown, under way (`recordStep`).
    private struct RecordedStep {
        var builder: DocumentDelta.Builder
        var finishes = Finishes()
        /// Every commit in it so far was an agent's.
        var byAgent = true
    }

    /// Where a commit comes from: an editing view's (`EditContext`), or anything else.
    enum Origin { case ordinary, editing }

    weak var editor: CanvasEditor?
    /// The editor's undo participants, found once its services are made.
    var participants: [any UndoParticipant] = []
    private(set) var undos: [Step] = []
    private(set) var redos: [Step] = []
    private var open: OpenStep?
    /// How many steps have been opened.
    private var opened = 0
    private var recorded: RecordedStep?
    /// How deep in actions: 0 at none. Only the outermost counts.
    private var depth = 0
    /// The names of the groups under way, outermost first (nil for an unnamed action).
    private var groupNames: [String?] = []
    /// A press is under way (`pressBegan` to `pressEnded`).
    private var isInPress = false
    /// An editing session is under way.
    private var isEditing = false
    /// Editing began inside the action under way: when it ends, its step goes on as the editing one.
    private var editingBeganInAction = false
    /// What the editing session's step is called (`Editable.editingStepName`); nil: "Typing".
    private var editingName: String?
    /// The key the canvas last had a stroke of, until it's let go (`keyReleased`).
    private var keyDown: KeyStroke?
    /// The card showing that holds a step: its id and the name of its step (`keep`).
    private var keptRun: (key: AnyHashable, name: String)?
    /// The card was shown inside an action and takes its step on (`CanvasCard.adoptsPress`): when the
    /// action ends, its open step stays open as the card's, to close with the card.
    private var adoptsAction = false
    /// The last step the action under way recorded on a board that isn't shown (`recordStep`): its next commit
    /// there is part of it, while the step is the newest.
    private var far: (builder: DocumentDelta.Builder, at: Int)?
    /// The last step that was a run of commits under one key, or a group under one, and where it is on the stack: what `resume` or
    /// `group(_:goingOnWith:_:)` goes on with, while it is the newest.
    private var lastRun: (key: AnyHashable, step: OpenStep, at: Int)?
    /// The step last closed, whatever it was, and where it is on the stack: what `joiningNewest(_:)` goes on with, while it is the newest.
    private var newest: (step: OpenStep, at: Int)?
    /// A commit is under way (`willCommit`): what a step closing then would finish with is dropped.
    private var isCommitting = false
    /// What a commit from outside the file is taken into the steps with, once it's in the file and before anybody hears it.
    var willTakeIn: (() -> Void)?
    /// What the commits from outside under way finish with (`finishing`), which is from outside too.
    private var outside = Finishes()

    init() {}

    /// Called with each event, for the host (`BoardDocument` counts the board's changes with them).
    @_spi(Host) public var didChange: (@MainActor (UndoEvent) -> Void)?

    // MARK: Reading

    /// Whether there's a step to undo: the open one, with changes, or one on the stack whose board
    /// can be shown.
    var hasUndo: Bool { openHasChanges || canApply(undos.last) }

    /// Whether there's a step to redo whose board can be shown.
    var hasRedo: Bool { canApply(redos.last) }

    /// The board the newest step to undo was made on (once the open one is closed, as undo closes it).
    var undoBoard: BoardID? { undos.last?.delta.board }

    /// The board the newest step to redo was made on.
    var redoBoard: BoardID? { redos.last?.delta.board }

    /// A step is undone and redone on the board it was made on, which is shown first if it isn't.
    /// That board can always be shown, since steps come back last in, first out, and every change
    /// to the file is one: the file is as the step left it. Were it ever not (`canShow`), the step
    /// isn't undone or redone, and stays where it is.
    private func canApply(_ step: Step?) -> Bool {
        guard let step, let editor else { return false }
        return CanvasEditor.canShow(step.delta.board, in: editor.storedFile, registry: editor.registry)
    }

    /// Whether the open step has changed the board: it touched a shape that isn't as it was. (A
    /// run typed and typed back has touched shapes, but changed nothing: closing it drops it, and
    /// Undo would undo the step before it.) Costs the shapes it touched, at most.
    private var openHasChanges: Bool {
        guard let open, open.builder.isHolding, let editor else { return false }
        return open.builder.hasChanges(now: editor.storedFile)
    }

    /// See `CanvasEditor.canUndo`, which also waits for a press's session and a transaction.
    public var canUndo: Bool { editor?.canUndo ?? false }
    /// See `CanvasEditor.canRedo`.
    public var canRedo: Bool { editor?.canRedo ?? false }

    /// The name of the step undo would undo: nil for a plain "Undo".
    public var undoName: String? {
        if openHasChanges { return open?.name }
        return canApply(undos.last) ? undos.last?.name : nil
    }

    /// The name of the step redo would redo: nil for a plain "Redo".
    public var redoName: String? { canApply(redos.last) ? redos.last?.name : nil }

    /// A press is under way and its step has changes: an autosave that can wait, waits, so it
    /// doesn't split the press.
    @_spi(Host) public var isPressing: Bool { isInPress && open?.builder.isHolding == true }

    /// A key is held down whose step is open for its repeats, with changes (a held arrow key's
    /// nudges): what can wait, waits, as for a press, so it doesn't split them (an autosave, a change
    /// that comes from outside). The step closes as the key is let go.
    public var isKeyHolding: Bool {
        guard let keyDown, let open, case .held(let key) = open.holder, open.builder.isHolding else { return false }
        return Self.isSameKey(keyDown, key)
    }

    /// A press is held, changes or not: from the press to its release, whatever commits is part of
    /// its step, whoever commits it. What changes the board for someone else (the command line's
    /// `draw`) waits for the release, so that its change is a step of its own.
    public var isPressHeld: Bool { isInPress }

    /// An action is under way (a press, a key, a command, a group): it owns the open step.
    var isInAction: Bool { depth > 0 }

    /// Somebody is in the middle of something: an action, a press, a key held for its repeats, or a commit on another board. What
    /// comes from outside the file waits (`CanvasEditor.canTakeFromOutside`).
    var isBusy: Bool {
        if case .held? = open?.holder { return true }
        return depth > 0 || isInPress || recorded != nil
    }

    /// Whether a step to undo or redo, or the one open, was made on the board a shape owns, or reached it, so would put back what was
    /// on it: what something outside the file keeps there (`CanvasEditor.fromOutside(_:)`) isn't taken out of the file while one does.
    public func needsBoard(of id: ShapeID) -> Bool {
        guard let file = editor?.file else { return false }
        // Its own board, and each under one of the shapes there, a board now empty too.
        var boards: Set<BoardID> = [BoardID(owner: id)], next = [BoardID(owner: id)]
        while let board = next.popLast() {
            for shape in file[board].shapes where boards.insert(BoardID(owner: shape.id)).inserted { next.append(BoardID(owner: shape.id)) }
        }
        return reaches(boards)
    }

    /// Whether a step was made on one of `boards`, or reached one.
    func reaches(_ boards: Set<BoardID>) -> Bool {
        guard !boards.isEmpty else { return false }
        func reaches(_ delta: DocumentDelta) -> Bool { boards.contains(delta.board) || delta.boards.keys.contains(where: boards.contains) }
        return undos.contains { reaches($0.delta) } || redos.contains { reaches($0.delta) }
            || open.map { step in boards.contains(step.builder.board) || boards.contains(where: step.builder.holds) } ?? false
    }

    /// Takes a commit from outside the file into every step there is (`CanvasEditor.fromOutside(_:)`), as though what it wrote had
    /// been so before the first of them. The steps are what differs between the file at one moment and at the next, so the file is taken
    /// back through those to undo, and on through those to redo, and at each moment has the news put in it (`OutsideNews.taken(into:)`):
    /// what differs then is the step. So each undoes and redoes exactly what somebody did, over the file as it is, whichever boards
    /// the outside took things to or from. Costs what the steps changed, and the boards the commit wrote for each.
    func takeIn(from old: CanvasFile, to new: CanvasFile, on board: BoardID, _ changes: ChangeSet) {
        guard let editor, !undos.isEmpty || !redos.isEmpty || open != nil else { return }
        let news = OutsideNews(from: old, to: new, on: board, changes, registry: editor.registry, layout: editor.layoutSource)
        let now = news.taken(already: new)
        func rebased(_ step: Step, from before: OutsideNews.Taken, to after: OutsideNews.Taken) -> Step {
            Step(name: step.name, delta: step.delta.takingIn(news, from: before, to: after), before: step.before, after: step.after, byAgent: step.byAgent, number: step.number)
        }
        let count = undos.count
        var file = old, after = now
        if let builder = open?.builder {
            file.apply(builder.delta(now: old).inverted)
            let before = news.taken(into: file)
            open?.builder.takeIn(news, from: before, to: now)
            after = before
        }
        for index in undos.indices.reversed() {
            file.apply(undos[index].delta.inverted)
            let before = news.taken(into: file)
            // The last run, and what joins the newest step, go on from where that step began.
            if index == count - 1, lastRun?.at == count { lastRun?.step.builder.takeIn(news, from: before, to: after) }
            if index == count - 1, newest?.at == count { newest?.step.builder.takeIn(news, from: before, to: after) }
            undos[index] = rebased(undos[index], from: before, to: after)
            after = before
        }
        (file, after) = (old, now)
        for index in redos.indices.reversed() {
            file.apply(redos[index].delta)
            let next = news.taken(into: file)
            redos[index] = rebased(redos[index], from: after, to: next)
            after = next
        }
        // One the outside left nothing of has nothing to undo.
        undos.removeAll { $0.delta.isEmpty }
        redos.removeAll { $0.delta.isEmpty }
        if undos.count != count || lastRun?.at != count { lastRun = nil }
        if undos.count != count || newest?.at != count { newest = nil }
        far = nil
    }

    func takeInWaiting() {
        let waiting = willTakeIn
        willTakeIn = nil
        waiting?()
    }

    /// Runs what the commits from outside finish with, as commits from outside.
    func finishOutside() { runFinishes { outside.take() } }

    // MARK: Grouping

    /// Everything `body` commits is one step, named `name` (unless a group it's in has a name); in
    /// any action (a press, a key, a command, another group), part of that one's step.
    @discardableResult
    public func group<T>(_ name: String? = nil, _ body: () throws -> T) rethrows -> T {
        actionBegan(name)
        defer { actionEnded() }
        return try body()
    }

    /// `group`, but its commits go into the step of the last group under the same `key`, where nothing has been done since: it is still
    /// the newest step, nothing was saved, and what the step open now did, if one is, came to nothing. So what takes back what that group
    /// did, as no Undo (a text's own undo, of words that put a shape down), leaves neither step, and an Undo then is of what came before.
    /// With anything done since, a step of its own, which a later group under `key` goes on with in turn.
    @discardableResult
    public func group<T>(_ name: String? = nil, goingOnWith key: AnyHashable, _ body: () throws -> T) rethrows -> T {
        if goOn(with: key) {
            depth += 1
            groupNames.append(name)
        } else {
            actionBegan(name)
        }
        defer {
            if depth == 1, open?.holder == .action { open?.key = key }
            actionEnded()
        }
        return try body()
    }

    /// Opens the last step closed again, if it is the one made under `key` and nothing has been done since.
    private func goOn(with key: AnyHashable) -> Bool {
        guard depth == 0, lastRun?.key == key, !openHasChanges else { return false }
        close()
        guard let last = lastRun, last.key == key, last.step.key == key, last.at == undos.count, last.step.builder.board == editor?.board else { return false }
        undos.removeLast()
        // Open now, not on the stack: one that comes to nothing must leave nothing to go on with, where another's step then stands.
        (lastRun, newest) = (nil, nil)
        open = last.step
        return true
    }

    /// A new gesture began where the editor can't see it (a click in a panel, the keyboard moving to
    /// another field): ends a run of commits under one coalescing key, or a held key's, so the next
    /// is a step of its own. Never ends a press's, an action's or an editing session's step.
    public func seal() {
        switch open?.holder {
        case .run?, .held?: if depth == 0 { close() }
        default: break
        }
    }

    /// Goes on with the run of commits under `key` though it was sealed, so the next commit under it is in its step: what a step asked for
    /// and has to wait for (a model's answer about the words it wrote) lands in the step that asked, whatever was clicked or looked at
    /// meanwhile. Whether it does: false once anything else was committed, undone or saved, and in an action, whose commits are its own.
    @discardableResult
    public func resume(_ key: AnyHashable) -> Bool {
        if open != nil { return open?.holder == .run(key) && depth == 0 }
        guard depth == 0, !isEditing, let run = lastRun, run.key == key, run.step.key == nil, run.at == undos.count,
              run.step.builder.board == editor?.board else { return false }
        undos.removeLast()
        (lastRun, newest) = (nil, nil)
        open = run.step
        return true
    }

    /// `body`'s commits go into the newest step, whatever it was: what follows from it and could be written only once something was worked
    /// out (the room that lines pulled off the board take, as a tick brings another). Never a step of its own, which Undo would stop at, nor
    /// one that takes away what there is to redo: false, and `body` isn't run, in an action, with something to redo, or with nothing done since
    /// the last undo, redo or save. A step open for more of the same (an editing session's own, a run of nudges) is the newest, and goes on
    /// after; one that closed before the editing did (a name typed that became a note's words) is too, until something else is typed.
    public func joiningNewest(_ body: () -> Void) -> Bool {
        let goesOn = open != nil, found = goesOn ? open : newest?.at == undos.count ? newest?.step : nil
        guard depth == 0, redos.isEmpty, let last = found, last.builder.board == editor?.board else { return false }
        if !goesOn {
            undos.removeLast()
            (lastRun, newest) = (nil, nil)
            open = last
        }
        join(body)
        if !goesOn { close() }
        return true
    }

    /// `body` runs as the step open now closes, whatever closes it (a held key let go, another action, Undo, another
    /// board shown), and what it commits is that step's last: a held arrow key's nudges settle into or out of a
    /// container once, as the key is let go, not at every repeat. One a `key` a step: asked again under the same key,
    /// the later body runs in its place. With no step open, nothing runs. A body the step closes where nothing may
    /// commit (inside a commit) is dropped. One asked for as another commits runs after it. Whether a step was open to take it.
    ///
    /// Asked by a service as it hears a commit, it is that commit's step that takes it, and where the commit is a step of
    /// its own it closes once every service has it: how what follows from a commit is written in its step. A commit on a
    /// board that isn't shown (`transact(on:)`) is always one, and its body commits on that board (`openBoard`) to be in it.
    /// What a commit from outside the file is finished with (`CanvasEditor.fromOutside(_:)`) is from outside too, and no step's.
    @discardableResult
    public func finishing(_ key: AnyHashable, _ body: @escaping @MainActor () -> Void) -> Bool {
        // What follows from what the app wrote by itself it writes by itself too, whenever the step closes.
        var body = body
        if let editor, editor.isByItself {
            let plain = body
            body = { [weak editor] in editor?.byItself { plain() } }
        }
        if editor?.isFromOutside == true {
            outside.ask(key, body)
        } else if recorded != nil {
            recorded?.finishes.ask(key, body)
        } else if open != nil {
            open?.finishes.ask(key, body)
        } else {
            return false
        }
        return true
    }

    /// Whether the step open now finishes with something under `key` (`finishing`): false once it has closed.
    public func willFinish(_ key: AnyHashable) -> Bool { open?.finishes.holds(key) ?? false }

    /// The board the step open now is made on, where what it finishes with (`finishing`) commits (`transact(on:)`); nil with none open.
    public var openBoard: BoardID? { recorded?.builder.board ?? open?.builder.board }

    /// A card with a step name shows: commits under `key` are one step called `name` until `letGo`. A
    /// step kept under another key or name closes. Opens nothing, so the press a card is shown in keeps
    /// its own step, unless the card `adopts` it and is shown inside an action: that action's step is
    /// then the card's when the action ends, and keeps its name.
    func keep(_ key: AnyHashable, named name: String, adopting adopts: Bool = false) {
        if case .kept(let kept)? = open?.holder, kept != key || keptRun?.name != name { close() }
        keptRun = (key, name)
        adoptsAction = adopts && depth > 0
    }

    /// The card holds no step now (it closed, or its step name went): the step it held closes. Never
    /// another holder's, since this runs inside the commit that deleted the card's shape, when the open
    /// step may be that commit's.
    func letGo() {
        if case .kept? = open?.holder { close() }
        keptRun = nil
        adoptsAction = false
    }

    /// A save point: closes the open step, whatever holds it. Later commits of the same press, run or
    /// editing session make a step of their own, so a board saved mid-step can undo to exactly what
    /// was saved.
    @_spi(Host) public func breakStep() {
        far = nil
        close()
        (lastRun, newest) = (nil, nil)
    }

    /// Forgets every step (a new document is in place): nothing to undo or redo.
    @_spi(Host) public func clear() {
        open = nil
        far = nil
        (lastRun, newest) = (nil, nil)
        undos = []
        redos = []
        didChange?(.cleared)
    }

    // MARK: What follows from a step

    /// Which step what's being done is in: the open one, else the newest. Nil with neither.
    public var stepMark: Int? { open?.number ?? (newest?.at == undos.count ? newest?.step.number : nil) }

    /// The shapes of the open step, where it has changed any: it's somebody's, under way (words being typed, a run of nudges).
    public var shapesUnderWay: Set<ShapeID> {
        guard openHasChanges, let open, let editor else { return [] }
        return open.builder.delta(now: editor.storedFile).shapeIDs
    }

    /// All that the open step has come to so far; nil with none open.
    var openDelta: DocumentDelta? {
        guard let open, let editor else { return nil }
        return open.builder.delta(now: editor.storedFile)
    }

    /// `body`'s commits follow from the step `mark` names (`stepMark`), worked out later than it: they go into that step where it's the open
    /// one or the newest, and else into a step of their own called `name`, so undoing what was done since never takes them back. A step under
    /// way that isn't `mark`'s is somebody's: what follows goes under it, and it stays open. `body` must then write none of its shapes
    /// (`shapesUnderWay`), which undoing it would put back. Returns the step they went into, to follow next; nil where `body` isn't run, in an
    /// action or with something to redo, or changed nothing.
    ///
    /// `beneath` names a step that was under way while what follows waited for it, over `mark`'s: once it has closed, what follows goes into
    /// `mark`'s all the same, under it (`slip`), so the first Undo still takes back what that step did. `body` then only moves and resizes.
    @discardableResult
    public func follow(_ mark: Int?, beneath: Int? = nil, as name: String, _ body: () -> Void) -> Int? {
        guard depth == 0, redos.isEmpty, recorded == nil, let editor else { return nil }
        if let beneath, let mark, !openHasChanges {
            close()
            if undos.count > 1, undos[undos.count - 1].number == beneath, undos[undos.count - 2].number == mark,
               undos[undos.count - 1].delta.board == editor.board, undos[undos.count - 2].delta.board == editor.board {
                slip(name, body)
                return mark
            }
        }
        if let open, open.number == mark, open.builder.board == editor.board {
            join(body)
            return mark
        }
        guard openHasChanges else {
            // An editing session with nothing typed yet, say.
            close()
            if let last = newest, last.step.number == mark, last.at == undos.count, last.step.builder.board == editor.board {
                undos.removeLast()
                (lastRun, newest) = (nil, nil)
                open = last.step
                join(body)
                close()
                return mark
            }
            let count = undos.count
            group(name, body)
            return undos.count > count ? newest?.step.number : nil
        }
        let held = open, under = newest.flatMap { $0.at == undos.count ? $0.step : nil }, count = undos.count
        open = nil
        defer { open = held }
        group(name, body)
        guard undos.count > count, let made = newest?.step else { return nil }
        guard var step = under, step.number == mark, step.builder.board == made.builder.board else { return made.number }
        // One step with the one it follows. Its changes are taken as they are: read again, a shape of the step under way would be as that
        // has it now.
        let added = undos.removeLast()
        let last = undos.removeLast()
        undos.append(Step(name: last.name, delta: last.delta.then(added.delta), before: last.before, after: last.after, byAgent: last.byAgent, number: last.number))
        step.builder.take(made.builder)
        (lastRun, newest) = (nil, (step, undos.count))
        return mark
    }

    /// `body`'s commits go into the step under the newest, as though made before the newest was. What `body` moved or resized that the newest
    /// step had written too is moved as far from where that step found it, so undoing the newest leaves it where `body` put it, but as it was
    /// before, and nothing of `body`'s. What the newest step made stays the newest's.
    private func slip(_ name: String, _ body: () -> Void) {
        let count = undos.count
        group(name, body)
        guard undos.count > count, let made = undos.popLast() else { return }
        let top = undos.removeLast(), under = undos.removeLast()
        var earlier: [ShapeID: DocumentDelta.Change] = [:], later = top.delta.changes
        for (id, change) in made.delta.changes {
            guard let written = later[id] else {
                earlier[id] = change
                continue
            }
            later[id] = DocumentDelta.Change(before: written.before, after: change.after)
            guard var before = written.before, let was = change.before?.box, let now = change.after?.box, let box = before.box else { continue }
            before.box = CGRect(x: box.minX + now.minX - was.minX, y: box.minY + now.minY - was.minY,
                                width: box.width + now.width - was.width, height: box.height + now.height - was.height)
            earlier[id] = DocumentDelta.Change(before: written.before, after: before)
            later[id] = DocumentDelta.Change(before: before, after: change.after)
        }
        let delta = under.delta.then(DocumentDelta(earlier, on: under.delta.board))
        undos.append(Step(name: under.name, delta: delta, before: under.before, after: under.after, byAgent: under.byAgent, number: under.number))
        undos.append(Step(name: top.name, delta: top.delta.replacing(later), before: top.before, after: top.after, byAgent: top.byAgent, number: top.number))
        (lastRun, newest) = (nil, nil)
    }

    /// `body`'s commits go into the open step, as though its own action were under way.
    private func join(_ body: () -> Void) {
        guard let holder = open?.holder, let byAgent = open?.byAgent else { return }
        open?.holder = .action
        depth += 1
        groupNames.append(nil)
        body()
        depth -= 1
        groupNames.removeLast()
        open?.holder = holder
        // Whose the step is stays: what follows from it is nobody's.
        open?.byAgent = byAgent
    }

    // MARK: What the editor tells it

    func actionBegan(_ name: String? = nil) {
        // An editing session's step stays open through an action that commits nothing of its own
        // (Undo, which ends editing: the view's closing save is still the session's).
        if depth == 0, !isEditingStepOpen { close() }
        depth += 1
        groupNames.append(name)
    }

    /// A key pressed on the canvas: an action, whose step, if it commits something, stays open for
    /// the key's repeats (a held arrow key's nudges are one step), which go on in it; its release
    /// (`keyReleased`), or anything else, closes it.
    func key<T>(_ stroke: KeyStroke, _ body: () throws -> T) rethrows -> T {
        let key = KeyStroke(stroke.characters, modifiers: stroke.modifiers, numberRowKey: stroke.numberRowKey)
        keyDown = key
        if stroke.isRepeat, depth == 0, open?.holder == .held(key) {
            open?.holder = .action
            depth += 1
            groupNames.append(nil)
        } else {
            actionBegan()
        }
        defer { actionEnded(holding: key) }
        return try body()
    }

    /// A key let go on the canvas (nil: every key, as the canvas lost the keyboard): the step its
    /// strokes held open for their repeats closes. Keys are matched by what they type, whatever the
    /// modifiers (⇧ may come up before the arrow it was held with).
    func keyReleased(_ stroke: KeyStroke?) {
        if let keyDown, stroke.map({ Self.isSameKey($0, keyDown) }) ?? true { self.keyDown = nil }
        guard depth == 0, case .held(let key)? = open?.holder, stroke.map({ Self.isSameKey($0, key) }) ?? true else { return }
        close()
    }

    private static func isSameKey(_ a: KeyStroke, _ b: KeyStroke) -> Bool { a.characters.lowercased() == b.characters.lowercased() }

    func actionEnded(holding key: KeyStroke? = nil) {
        precondition(depth > 0, "an action ended that didn't begin")
        depth -= 1
        groupNames.removeLast()
        guard depth == 0 else { return }
        far = nil
        if editingBeganInAction, isEditing {
            open?.holder = .editing
            open?.editingName = editingName
        } else if adoptsAction, let run = keptRun, open?.holder == .action {
            open?.holder = .kept(run.key)
            // A press that named nothing is the card's, or the menu would read a bare "Undo".
            if open?.firstName == nil { open?.firstName = run.name }
        } else if let key, open?.holder == .action {
            open?.holder = .held(key)
        } else if !isEditingStepOpen {
            close()
        }
        editingBeganInAction = false
        adoptsAction = false
    }

    /// A press began. One whose release never came (a lost mouse-up) ends first.
    func pressBegan() {
        if isInPress { pressEnded() }
        isInPress = true
        actionBegan()
    }

    func pressEnded() {
        guard isInPress else { return }
        isInPress = false
        actionEnded()
    }

    /// Whether the action under way put `id` on the board, so editing it now is part of making it.
    func isMaking(_ id: ShapeID) -> Bool { depth > 0 && open?.builder.adds(id) == true }

    func editingBegan(stepName: String? = nil) {
        isEditing = true
        editingName = stepName
        if depth == 0 { close() } else { editingBeganInAction = true }
    }

    /// After the editing view's teardown, so what it saves as it closes is part of its step.
    func editingEnded() {
        isEditing = false
        editingBeganInAction = false
        if depth == 0 { close() }
    }

    /// A commit is about to take the document from `old`, as `changes` says: it goes into the step
    /// it's part of, which opens (and clears what there was to redo) if none is.
    func willCommit(_ changes: ChangeSet, from old: CanvasFile, name: String?, renaming rename: String? = nil, coalescing key: AnyHashable?, origin: Origin) {
        if let holder = opening(coalescing: key, origin: origin) {
            // Inside a commit: the transaction has built its document, and what the step closing would
            // finish with would be written over (`willTransact` closed it first, if it could).
            isCommitting = true
            close()
            isCommitting = false
            openStep(holder)
            if holder == .editing { open?.editingName = editingName }
            if case .kept = holder { open?.firstName = keptRun?.name }
        }
        guard var step = open else { return }
        step.builder.willCommit(changes, from: old)
        step.byAgent = step.byAgent && changes.byAgent
        if step.groupName == nil { step.groupName = groupNames.lazy.compactMap { $0 }.first }
        if let rename { step.firstName = rename } else if step.firstName == nil { step.firstName = name }
        open = step
    }

    /// The step a commit under `key`, from `origin`, opens, the one open closing first; nil when it goes
    /// into the one open. An editing view's commit joins its session's step; anything else an action
    /// commits ends that step and is the action's own.
    private func opening(coalescing key: AnyHashable?, origin: Origin) -> Holder? {
        if depth > 0 {
            return open == nil || (open?.holder == .editing && origin != .editing) ? .action : nil
        } else if origin == .editing, isEditing {
            return open?.holder != .editing ? .editing : nil
        } else if let key, let kept = keptRun, kept.key == key {
            return open?.holder != .kept(key) ? .kept(key) : nil
        } else if let key {
            return open?.holder != .run(key) ? .run(key) : nil
        }
        return .single
    }

    /// A transaction on the board shown is about to read the document, its commit under `key`, from
    /// `origin`. If that commit would close the open step and the step finishes with something
    /// (`finishing`: a held key's nudges settling), it closes now, so what it finishes with commits
    /// before the transaction reads the document, never inside its commit, which would write over
    /// it. A transaction that then commits nothing has closed it all the same, as anything else that
    /// happens does.
    func willTransact(coalescing key: AnyHashable?, origin: Origin) {
        guard open?.finishes.isEmpty == false, opening(coalescing: key, origin: origin) != nil else { return }
        close()
    }

    /// The same of a transaction on a board that isn't shown, whose commit closes a step that reached that board (`recordStep`).
    func willTransact(on board: BoardID) {
        guard let open, !open.finishes.isEmpty, open.builder.holds(board) else { return }
        close()
    }

    /// A commit on a board that isn't shown (`transact(on:)`), about to take the file from `old` as
    /// `changes` (that board's) says: a step of its own, made on that board and named `name`, which
    /// opens and closes around `commit` (the participants' snapshots before it and after services
    /// hear it, and what they finish it with). It goes on the stack at once, under the step open on the board shown, if there's
    /// one, which stays open and comes after it: the two are on different boards. An action's commits on
    /// one such board, one after another, are one step there (a draw on a board not shown, which writes
    /// some of what it drew again).
    func recordStep(on board: BoardID, name: String?, changes: ChangeSet, from old: CanvasFile, _ commit: () -> Void) {
        guard let editor else { return commit() }
        // What finishes the step being recorded, on its board, is part of it.
        if recorded?.builder.board == board {
            recorded?.builder.willCommit(changes, from: old)
            if !changes.byAgent { recorded?.byAgent = false }
            return commit()
        }
        // A step that holds a board this one reaches whole (a card's, that reached it), its own or any it
        // adds, removes or changes, would take this one in, in its after and its before alike: it closes
        // first, so each undoes and redoes exactly. The transaction has read those boards, so what it would finish with is dropped.
        if let open, open.builder.holds(board) || changes.boardsReached.contains(where: open.builder.holds) {
            isCommitting = true
            close()
            isCommitting = false
        }
        // The step this commit goes on with: the newest, which this action recorded on this board.
        let begun = far.flatMap { $0.at == undos.count && $0.builder.board == board ? $0.builder : nil }
        let joined = begun == nil ? nil : undos.popLast()
        var step = RecordedStep(builder: begun ?? DocumentDelta.Builder(board: board, outsideUndo: editor.registry.fileValuesOutsideUndo))
        step.builder.willCommit(changes, from: old)
        step.byAgent = changes.byAgent && joined?.byAgent != false
        let before = joined?.before ?? snapshots()
        redos = []
        if joined == nil { didChange?(.began) }
        let outer = recorded
        recorded = step
        commit()
        if editor.canTransact { runFinishes { recorded?.finishes.take() ?? [] } }
        let builder = (recorded ?? step).builder, byAgent = (recorded ?? step).byAgent, delta = builder.delta(now: editor.storedFile)
        recorded = outer
        guard !delta.isEmpty else {
            far = nil
            didChange?(.discarded)
            return
        }
        undos.append(Step(name: joined?.name ?? name, delta: delta, before: before, after: snapshots(), byAgent: byAgent))
        far = depth > 0 ? (builder, undos.count) : nil
        didChange?(.closed)
    }

    /// Services have heard the commit: a step of one commit closes.
    func didCommit() {
        if open?.holder == .single { close() }
    }

    /// An editing session's step is open, and the session is under way.
    private var isEditingStepOpen: Bool { isEditing && open?.holder == .editing }

    private func openStep(_ holder: Holder) {
        guard let editor else { return }
        redos = []
        opened += 1
        open = OpenStep(holder: holder, builder: DocumentDelta.Builder(board: editor.board, outsideUndo: editor.registry.fileValuesOutsideUndo), before: snapshots(),
                        number: opened)
        didChange?(.began)
    }

    /// Closes the open step: onto the stack, or, if it came to nothing, dropped. What it was to finish with
    /// (`finishing`) runs first, as an action of the step's, so its commits are the step's.
    func close() {
        let holder = open?.holder
        if open?.finishes.isEmpty == false, !isCommitting, editor?.canTransact == true {
            open?.holder = .action
            depth += 1
            groupNames.append(nil)
            runFinishes { open?.finishes.take() ?? [] }
            depth -= 1
            groupNames.removeLast()
        }
        guard var step = open, let holder, let editor else { return }
        step.holder = holder
        open = nil
        let delta = step.builder.delta(now: editor.storedFile)
        guard !delta.isEmpty else {
            didChange?(.discarded)
            return
        }
        undos.append(Step(name: step.name, delta: delta, before: step.before, after: snapshots(), byAgent: step.byAgent, number: step.number))
        if case .run(let key) = step.holder { lastRun = (key, step, undos.count) } else { lastRun = step.key.map { ($0, step, undos.count) } }
        newest = (step, undos.count)
        didChange?(.closed)
    }

    func popUndo() -> Step? {
        (lastRun, newest) = (nil, nil)
        return undos.popLast()
    }

    func popRedo() -> Step? { redos.popLast() }

    func pushUndone(_ step: Step) {
        redos.append(step)
        didChange?(.undid)
    }

    /// Puts back what `snapshots()` took, as undoing a step does: for a press whose step comes to
    /// nothing, though it changed what the participants keep (a shape placed and taken away again
    /// with Escape, which selected it meanwhile).
    func restore(_ snapshots: [ObjectIdentifier: any Sendable]) {
        guard let editor else { return }
        for participant in participants {
            if let snapshot = snapshots[ObjectIdentifier(participant)] { participant.restoreUndoSnapshot(snapshot, in: editor) }
        }
    }

    func pushRedone(_ step: Step) {
        undos.append(step)
        didChange?(.redid)
    }

    /// What each participant keeps now (the selection), by participant: what undoing a step that
    /// opened now would restore.
    func snapshots() -> [ObjectIdentifier: any Sendable] {
        guard let editor, !participants.isEmpty else { return [:] }
        var snapshots: [ObjectIdentifier: any Sendable] = [:]
        for participant in participants { snapshots[ObjectIdentifier(participant)] = participant.undoSnapshot(in: editor) }
        return snapshots
    }
}
