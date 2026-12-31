import AppKit
import Canvas
import LanguageModels
import Mentions
import Selection
import Titles

/// Runs prompts for one editor, says on each card how its last turn stands, and writes what comes back into the file (`prompt-answers`). A run
/// costs the person money, so only what they press reaches this (`PromptRunning`): nothing here starts one by itself, and only a busy service is
/// asked again (inside `LanguageModel.stream`).
///
/// A press takes the runs as `PromptRequest` has them then, puts the words asked on the card as a turn, and keeps going whatever is edited, turned
/// or shown after. It's stopped by Stop, by its turn leaving its card however it goes (Delete from Here, Undo, the card deleted), by the editor
/// going (the board closed) and by the app quitting, and what came is kept.
@MainActor
public final class PromptRunner {
    /// A prompt's full page, kept up as its answers come.
    weak var page: (any AnswerPage)?
    /// One run of a press: one under way, or one over with what's kept of it.
    private struct Going {
        var run: PromptRun
        /// What it was asked, for one this press runs; nil for one only kept beside it.
        var request: PromptRequest.Run?
        /// Set once it's over.
        var kept: PromptAnswer?
        /// Set while it's under way.
        var ticket: UUID?
        var task: Task<Void, Never>?
        var sent: Date?
        /// Something came back for it: it got through.
        var isHeard = false
    }

    /// A prompt's runs since its button was pressed.
    private struct Press {
        let turn: PartID
        /// Every turn of its card then: what comes back is kept for them though the card, or this turn of it, is taken away meanwhile.
        let turns: [PartID]
        var rows: [Going]
        /// What they were sent and read, by the ids it's kept by.
        var texts: [String: String] = [:]

        var isLive: Bool { rows.contains { $0.ticket != nil } }
    }

    unowned let editor: CanvasEditor
    private let line: RunLine
    let reducesMotion: @MainActor () -> Bool
    private var presses: [ShapeID: Press] = [:]
    private var checking: Set<ShapeID> = []
    private var unsaid: Set<ShapeID> = []
    private var telling: ScheduledTask?
    private var ticker: ScheduledTask?
    private var ticks = 0
    private var lit: Set<ShapeID> = []
    /// The cards half way through turning over: when each began, and the side it turns to (`CardTurning.swift`).
    var turning: [ShapeID: (start: Duration, back: Bool)] = [:]
    var turner: ScheduledTask?
    /// A connection being dragged from an answer (`Keeping.swift`).
    var dragged: (connection: ShapeID, prompt: ShapeID)?
    var isWatchingKeys = false
    /// Whether the thread or one answer is kept, where a command said which; nil for a drag's ⌥.
    var keepingThread: Bool?
    private var quitting: NSObjectProtocol?

    init(editor: CanvasEditor, line: RunLine, reducesMotion: @escaping @MainActor () -> Bool) {
        self.editor = editor
        self.line = line
        self.reducesMotion = reducesMotion
        line.follow(self)
        // Another side of a talk, or another of its runs, has other rows.
        editor.promptBoard?.whenSaid { [weak self] prompt, said in
            if said == .look { self?.light(prompt) }
        }
        quitting = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopAll() }
        }
        watchSelection()
    }

    isolated deinit {
        if let quitting { NotificationCenter.default.removeObserver(quitting) }
        for press in presses.values {
            for row in press.rows {
                row.task?.cancel()
                if let ticket = row.ticket { line.leave(ticket) }
            }
        }
    }

    private var board: PromptBoard? { editor.promptBoard }
    func card(_ id: ShapeID) -> PromptCard? { editor.shape(inFile: id)?.typed(as: PromptCard.self)?.props }
    /// It with the side of its talk that's looked at.
    func shown(_ id: ShapeID) -> PromptCard? { board?.shownCard(of: id) }

    // MARK: What there is to show

    /// The runs of one of a prompt's turns: those under way, or else what's kept of it.
    func runs(of turn: PartID, on prompt: ShapeID) -> [PromptRun] {
        editor.promptRuns(of: turn, on: prompt, live: presses[prompt].flatMap { $0.turn == turn ? $0.rows.map(\.run) : nil })
    }

    func isRunning(_ prompt: ShapeID) -> Bool { presses[prompt]?.isLive == true }

    /// Of several runs of a turn the one that's read on its card: the only one, the one picked, or the one a later turn's went on from. Nil while
    /// the rows of them all show.
    func read(of turn: PartID, on prompt: ShapeID) -> Int? {
        guard let turns = shown(prompt)?.turns else { return nil }
        var read = board?.aimed(at: prompt).picked
        for asked in turns.reversed() {
            let runs = runs(of: asked.id, on: prompt), one = runs.count == 1 ? 0 : read.flatMap { runs.indices.contains($0) ? $0 : nil }
            if asked.id == turn { return one }
            read = one.map { runs[$0].from }
        }
        return nil
    }

    /// The words of a turn's answer: of the run that's read, or of the rows of several the one a mention of the prompt would get. With no turn, of
    /// the last that has any. Nil while there are none.
    func answer(of prompt: ShapeID, to turn: PartID? = nil) -> (turn: PartID, text: String)? {
        guard let turns = shown(prompt)?.turns else { return nil }
        guard let turn else { return turns.reversed().lazy.compactMap { self.answer(of: prompt, to: $0.id) }.first }
        let runs = runs(of: turn, on: prompt)
        let run = read(of: turn, on: prompt).map { runs[$0] } ?? runs.first(where: \.isWhole) ?? runs.first { !$0.text.isEmpty }
        return run.flatMap { $0.text.isEmpty ? nil : (turn, $0.text) }
    }

    /// Whether its last answer has all come, and shows to be dragged out.
    func canDragAnswer(_ prompt: ShapeID) -> Bool {
        guard board?.look(of: prompt).isTurned != true, let last = shown(prompt)?.turns.last, presses[prompt]?.isLive != true else { return false }
        // Several runs' rows are no answer: one has to be the one read.
        return read(of: last.id, on: prompt) != nil && answer(of: prompt, to: last.id) != nil
    }

    // MARK: Running

    public func run(_ prompts: [ShapeID]) { start(prompts.compactMap { id in (editor.service(PromptState.self)?.pressed(id)).map { (id, $0.press, $0.request) } }) }

    public func run(_ prompt: ShapeID, from turn: PartID) {
        ofSide(of: turn, on: prompt) {
            guard let asked = editor.service(PromptState.self)?.asking(prompt, from: turn) else { return }
            start([(prompt, asked.press, asked.request)])
        }
    }

    private func start(_ asked: [(id: ShapeID, press: PromptPress, request: PromptRequest)]) {
        // One that's running goes on: a double-click at the button is one press.
        let asked = asked.filter { id, press, request in
            guard !isBusy(id, for: press), !checking.contains(id) else { return false }
            guard request.obstacles.isEmpty, !request.runs.isEmpty else {
                turn(id, to: false)
                editor.promptParts?.prompt?.show(request.obstacles, of: id)
                page?.refused(id)
                return false
            }
            guard !editor.isReadOnly(inFile: id) else {
                editor.refuseChanges(to: [id])
                return false
            }
            return true
        }
        ifSignedIn(asked.map(\.id)) { runner in
            for (id, press, request) in asked { runner.ofSide(of: press.turn, on: id) { runner.start(press, request, of: id) } }
        }
    }

    /// Whether a press waits for what's running: one of several runs that's over may be asked again beside the rest.
    private func isBusy(_ prompt: ShapeID, for press: PromptPress) -> Bool {
        guard board?.standing(of: prompt) == .running else { return false }
        guard let going = presses[prompt], going.turn == press.turn, let only = press.only, going.rows.indices.contains(only) else { return true }
        return going.rows[only].ticket != nil
    }

    /// Whether anyone is signed in is asked of the model, which takes a moment; then `body`, or each prompt says that nobody is.
    private func ifSignedIn(_ prompts: [ShapeID], then body: @escaping @MainActor (PromptRunner) -> Void) {
        guard !prompts.isEmpty, let model = editor.languageModel else { return }
        checking.formUnion(prompts)
        Task { [weak self] in
            let method = await model.signInMethod()
            guard let self else { return }
            checking.subtract(prompts)
            guard method != nil else { return prompts.forEach(saySignedOut) }
            for id in prompts where board?.notice(of: id)?.words == ThreadStyle.notSignedIn { board?.say(nil as CardNotice?, of: id) }
            body(self)
        }
    }

    private func saySignedOut(_ prompt: ShapeID) {
        board?.say(CardNotice(ThreadStyle.notSignedIn, tone: .red, choices: [.init(ThreadStyle.notSignedInID, ThreadStyle.settings)]), of: prompt) { _ in
            AnthropicSettingsView.showSettings()
        }
    }

    /// Does `body` of the side of the talk `turn` is on, where only one side has it: a turn of Before is asked anew from the full page with the
    /// card on the board showing Now.
    private func ofSide(of turn: PartID?, on prompt: ShapeID, _ body: () -> Void) {
        guard let board, let turn, let card = card(prompt), let before = card.before else { return body() }
        let isBefore = before.turns.contains { $0.id == turn }, isNow = card.turns.dropFirst(before.parting(among: card.turns.count)).contains { $0.id == turn }
        guard isBefore || isNow else { return body() }
        board.meaning(prompt, { $0.showsBefore = isBefore }, body)
    }

    private func start(_ press: PromptPress, _ request: PromptRequest, of prompt: ShapeID) {
        guard editor.canTransact, let asked = shown(prompt)?.asked(at: press.turn), !isBusy(prompt, for: press) else { return }
        // One whose turn was taken back while it ran makes way.
        let beside = isRunning(prompt) && presses[prompt]?.turn == press.turn ? presses[prompt] : nil
        if beside == nil, isRunning(prompt) { stop(prompt, at: nil) }
        if let turn = press.turn, !press.places.isEmpty {
            retry(press, request.runs, of: turn, on: prompt, beside: beside)
        } else {
            // The side it's put on, and the room for what stands under it, are a part of its step.
            editor.service(PromptRoom.self)?.step(press.title(isBusy: false), on: prompt) { put(asked, press, request, on: prompt, beside: beside) }
        }
        // What's asked anew alone or retried stays where it stands; all else is the turn now last.
        if let turn = press.places.isEmpty ? card(prompt)?.turns.last?.id : press.turn { page?.asked(prompt, turn: turn, run: press.only ?? press.places.min() ?? 0) }
        light(prompt)
        startTicking()
    }

    /// Puts what's asked on the card as a turn, after the turns of the side looked at that come before it, and sends it. What it takes the place
    /// of is what was Before (`PromptCard.ask`).
    private func put(_ asked: any PromptAsking, _ press: PromptPress, _ request: PromptRequest, on prompt: ShapeID, beside: Press?) {
        guard let shown = shown(prompt) else { return }
        let requests = request.runs
        var turn = PromptTurn(text: asked.text, blanks: asked.askedBlanks, heard: request.heard)
        var kept = press.turn.map { editor.file.answers(to: $0) } ?? []
        // The answers beside one that's asked again alone go with it as they read, what came of them and what the person made of it.
        if let only = press.only, let was = press.turn.flatMap({ id in shown.turns.first { $0.id == id } }) {
            turn.edited = was.edited.filter { $0.run != only }
            // Pasted from another file, the person's words are all there is of them: each keeps its place, with nothing under it.
            if kept.isEmpty { kept = Array(repeating: PromptAnswer(at: Date()), count: was.editedRuns) }
        }
        let onBefore = board?.aimed(at: prompt).showsBefore == true, index = press.turn.flatMap { id in shown.turns.firstIndex { $0.id == id } } ?? shown.turns.count
        // What a reply to one of several answers leaves be: the others' threads, each where it was.
        let last = press.turn == nil && press.only != nil ? shown.turns.last.map { runs(of: $0.id, on: prompt) } ?? [] : []
        editor.transact { transaction in
            let answers = transaction.fileValue(PromptAnswersProperty.self)
            transaction.update(inFile: prompt) { $0.modify(as: PromptCard.self) { shape in
                shape.props.ask(turn, after: index, onBefore: onBefore, kept: answers)
                if press.turn == nil { (shape.props.text, shape.props.blanks) = ("", []) }
            } }
        }
        guard let card = card(prompt), card.turns.last?.id == turn.id else { return }
        var rows = requests.map { Going(run: PromptRun(.inLine(0), model: $0.model, filled: $0.filled, from: $0.from), request: $0) }
        var places: Range<Int> = rows.indices, picked: Int?
        if let only = press.only, press.turn != nil {
            // One of several asked again alone has the others beside it: their answers as they were, or as they come.
            let others = beside?.rows ?? kept.map { Going(run: PromptRun($0), kept: $0) }
            if others.indices.contains(only), let row = rows.first {
                rows = others
                rows[only] = row
                (places, picked) = (only..<only + 1, only)
            }
        } else if let only = press.only, last.count > 1 {
            let made = rows
            rows = []
            for (place, run) in last.enumerated() {
                guard place == only else {
                    let passed = PromptAnswer(model: run.model, filled: run.filled, from: place, passed: true, at: Date())
                    rows.append(Going(run: PromptRun(passed), kept: passed))
                    continue
                }
                (places, picked) = (rows.count..<rows.count + made.count, rows.count)
                rows += made
            }
        }
        replace(prompt, with: Press(turn: turn.id, turns: card.everyTurn.map(\.id), rows: rows, texts: beside?.texts ?? [:]))
        for place in places { begin(place, of: prompt) }
        // What the card shows is the thread, its new turn at its foot: one asked alone stays open.
        board?.look(at: prompt) { look in
            look.picked = picked
            look.isTurned = false
            look.showsBefore = false
        }
        publish(prompt)
    }

    /// Asks the runs that failed among some that worked again, where they are: the turn and the runs beside them stay as they are, and nothing of the
    /// card is written.
    private func retry(_ press: PromptPress, _ requests: [PromptRequest.Run], of turn: PartID, on prompt: ShapeID, beside: Press?) {
        guard let card = card(prompt), card.everyTurn.contains(where: { $0.id == turn }) else { return }
        var rows = beside?.rows ?? editor.file.answers(to: turn).map { Going(run: PromptRun($0), kept: $0) }
        let places = press.places.filter(rows.indices.contains)
        guard places.count == requests.count, !places.isEmpty else { return }
        for (place, request) in zip(places, requests) {
            rows[place] = Going(run: PromptRun(.inLine(0), model: request.model, filled: request.filled, from: request.from), request: request)
        }
        replace(prompt, with: Press(turn: turn, turns: card.everyTurn.map(\.id), rows: rows, texts: beside?.texts ?? [:]))
        for place in places { begin(place, of: prompt) }
        board?.look(at: prompt) { $0.isTurned = false }
        publish(prompt)
    }

    /// Takes `press` for a prompt. A run under way that it doesn't carry on is stopped first: nothing could stop it after.
    private func replace(_ prompt: ShapeID, with press: Press) {
        let carried = Set(press.rows.compactMap(\.ticket))
        for row in presses[prompt]?.rows ?? [] {
            guard let ticket = row.ticket, !carried.contains(ticket) else { continue }
            row.task?.cancel()
            line.leave(ticket)
        }
        presses[prompt] = press
    }

    private func begin(_ index: Int, of prompt: ShapeID) {
        guard let request = presses[prompt]?.rows[index].request, let model = editor.languageModel else { return }
        let ticket = line.join(), place = line.place(of: ticket) ?? 0
        let phase: PromptRun.Phase = place < RunLine.atATime ? .thinking(since: Date()) : .inLine(place)
        presses[prompt]?.rows[index] = Going(run: PromptRun(phase, model: request.model, effort: request.effort ?? "", filled: request.filled, from: request.from), request: request, ticket: ticket)
        let asked = request.asked(maxTokens: AnswerStyle.maxTokens)
        presses[prompt]?.rows[index].task = Task { [weak self] in
            guard await ModelTurns.runs.take() else { return }
            if !Task.isCancelled, self?.sent(ticket) == true {
                do throws(LanguageModelError) {
                    // Heard on the main actor from the start: held off it for the hop, this would outlive an editor that goes meanwhile.
                    let response = try await model.stream(asked) { @MainActor [weak self] event in self?.hear(event, ticket) }
                    self?.ended(ticket, .success(response))
                } catch {
                    self?.ended(ticket, .failure(error))
                }
            }
            await ModelTurns.runs.done()
        }
    }

    // MARK: What's heard

    private func find(_ ticket: UUID) -> (prompt: ShapeID, index: Int)? {
        for (prompt, press) in presses {
            if let index = press.rows.firstIndex(where: { $0.ticket == ticket }) { return (prompt, index) }
        }
        return nil
    }

    /// Its turn has come: false where it was stopped meanwhile.
    private func sent(_ ticket: UUID) -> Bool {
        guard let (prompt, index) = find(ticket) else { return false }
        let now = Date()
        presses[prompt]?.rows[index].sent = now
        presses[prompt]?.rows[index].run.phase = .thinking(since: now)
        // What goes with the request is said as it goes.
        if var row = presses[prompt]?.rows[index] {
            addSkills(to: &row, of: prompt)
            presses[prompt]?.rows[index] = row
        }
        publish(prompt)
        light(prompt)
        return true
    }

    private func hear(_ event: ModelEvent, _ ticket: UUID) {
        guard let (prompt, index) = find(ticket), var row = presses[prompt]?.rows[index] else { return }
        var isWords = false
        switch event {
        case .waiting(_, let seconds):
            row.run.phase = .busy(until: Date().addingTimeInterval(seconds))
            // Nothing of it has got there.
            if !row.isHeard { row.run.read = [] }
        case .thinking:
            row.isHeard = true
            addSkills(to: &row, of: prompt)
            if case .busy = row.run.phase { row.run.phase = .thinking(since: row.sent ?? Date()) }
        case .text(let words):
            row.isHeard = true
            addSkills(to: &row, of: prompt)
            row.run.text += words
            row.run.phase = .writing
            isWords = true
        case .read(let path, let outcome):
            row.isHeard = true
            addSkills(to: &row, of: prompt)
            if !loadSkill(at: path, outcome, in: &row, of: prompt) {
                let file = row.request?.files.first { $0.path.text == path }
                var given: String?
                if outcome == .sent, case .text(let text)? = file?.content { given = text }
                row.run.read.append(FileRead(path: path, file: file?.file, wasGiven: outcome == .sent, tokens: given.map { ModelTokens.estimate($0) } ?? 0, text: given.map { keep($0, for: prompt) },
                                             home: file?.skill))
            }
            if case .busy = row.run.phase { row.run.phase = .thinking(since: row.sent ?? Date()) }
        case .usage:
            return
        }
        presses[prompt]?.rows[index] = row
        if isWords { publishSoon(prompt) } else { publish(prompt) }
        if case .read = event { light(prompt) }
    }

    /// The skills go with the request, so they're said first, as it's sent: each loaded, or offered, or hidden by another's name.
    private func addSkills(to row: inout Going, of prompt: ShapeID) {
        guard row.run.read.isEmpty, let request = row.request else { return }
        let skills = request.skills, always = Set((skills.loaded + [skills.forced].compactMap(\.self)).map(\.skill))
        // One read for a turn before goes again with it, so it's loaded still.
        let had = Set(request.earlier.flatMap(\.read).map(\.path))
        for skill in skills.joined {
            let path = skills.path(FilePath.main.text, of: skill)
            guard !skill.isHidden else {
                row.run.read.append(FileRead(path: path, file: skill.page, skill: skill.name, wasGiven: false, isHidden: true))
                continue
            }
            let listing = skills.picks ? keep(skill.listing, for: prompt) : nil
            if always.contains(skill.skill) || had.contains(path) {
                let words = skills.words(of: skill)
                row.run.read.append(FileRead(path: path, file: skill.page, skill: skill.name, tokens: ModelTokens.estimate(words), text: keep(words, for: prompt),
                                             listing: listing, isForced: skill.name == skills.put))
            } else if skills.picks {
                row.run.read.append(FileRead(path: path, file: skill.page, skill: skill.name, wasGiven: false, tokens: ModelTokens.estimate(skill.listing),
                                             text: listing, listing: listing))
            }
        }
    }

    /// The model read an offered skill's `SKILL.md`: its row says it was loaded. False for any other read.
    private func loadSkill(at path: String, _ outcome: ModelRead, in row: inout Going, of prompt: ShapeID) -> Bool {
        guard outcome == .sent, let request = row.request, let path = ModelFiles.normalized(path),
              let index = row.run.read.firstIndex(where: { $0.skill != nil && !$0.hidden && $0.path.caseInsensitiveCompare(path) == .orderedSame }),
              let skill = request.skills.offered.first(where: { $0.page == row.run.read[index].file }) else { return false }
        guard !row.run.read[index].isLoaded else { return true }
        let words = request.skills.words(of: skill)
        row.run.read[index].wasGiven = true
        row.run.read[index].tokens = ModelTokens.estimate(words)
        row.run.read[index].text = keep(words, for: prompt)
        return true
    }

    /// Has a text kept with the press's answers, and says what by.
    private func keep(_ text: String, for prompt: ShapeID) -> String {
        let id = KeptAnswers.id(of: text)
        presses[prompt]?.texts[id] = text
        return id
    }

    private func ended(_ ticket: UUID, _ result: Result<ModelResponse, LanguageModelError>) {
        guard let (prompt, index) = find(ticket), var row = presses[prompt]?.rows[index] else { return }
        switch result {
        case .success(let response):
            addSkills(to: &row, of: prompt)
            if !response.text.isEmpty { row.run.text = response.text }
            presses[prompt]?.rows[index] = row
            let outcome: AnswerOutcome = switch response.stopReason {
            case .maxTokens, .contextWindow: .cutOff
            case .refusal: .declined
            default: .finished
            }
            close(index, of: prompt, outcome, outcome == .cutOff ? ThreadStyle.cutOff : outcome == .declined ? ThreadStyle.declined : "")
        case .failure(.cancelled):
            close(index, of: prompt, .stopped)
        case .failure(let error):
            // One that never got through was given nothing.
            if !row.isHeard { presses[prompt]?.rows[index].run.read = [] }
            close(index, of: prompt, .failed, Self.words(of: error))
        }
        settle(prompt)
    }

    /// What went wrong, in the card's words.
    private static func words(of error: LanguageModelError) -> String {
        switch error {
        case .network: ThreadStyle.offline
        case .usageLimit(_, let resets?):
            "\(error.message) · resets \(resets.formatted(date: resets.timeIntervalSinceNow < 86_400 ? .omitted : .abbreviated, time: .shortened))"
        default: error.message
        }
    }

    private func close(_ index: Int, of prompt: ShapeID, _ outcome: AnswerOutcome, _ reason: String = "") {
        guard var row = presses[prompt]?.rows[index], let ticket = row.ticket else { return }
        row.task = nil
        row.ticket = nil
        row.run.phase = .ended(outcome)
        row.run.reason = reason
        // White space alone is no answer to read or keep.
        if row.run.text.allSatisfy(\.isWhitespace) { row.run.text = "" }
        row.run.seconds = row.sent.map { Date().timeIntervalSince($0) } ?? 0
        row.kept = answer(of: row, outcome, on: prompt)
        presses[prompt]?.rows[index] = row
        line.leave(ticket)
    }

    private func answer(of row: Going, _ outcome: AnswerOutcome, on prompt: ShapeID) -> PromptAnswer {
        var files: [String: PromptRequest.Exchange.Read] = [:]
        for read in row.request?.earlier.flatMap(\.read) ?? [] { files[read.path] = read }
        // A skill loaded for a turn before is among its skills' rows already.
        for read in row.run.read where read.skill != nil { files[read.path] = nil }
        let carried = files.sorted { $0.key < $1.key }.map { path, read in
            FileRead(path: path, file: read.file ?? row.request?.files.first { $0.path.text == path }?.file, tokens: ModelTokens.estimate(read.text),
                     text: keep(read.text, for: prompt), home: read.skill)
        }
        let went = (row.request?.earlier ?? []).filter(\.isEdited).map { ($0.turn.description, KeptAnswers.id(of: $0.claude)) }
        return PromptAnswer(text: row.run.text, outcome: outcome, reason: row.run.reason, model: row.run.model, effort: row.request?.effort ?? "",
                     filled: row.run.filled, from: row.run.from, message: row.request.map { keep($0.message, for: prompt) } ?? "", read: row.run.read,
                     carried: carried, went: Dictionary(went) { first, _ in first }, seconds: row.run.seconds > 0 ? row.run.seconds : row.sent.map { Date().timeIntervalSince($0) } ?? 0, at: Date())
    }

    // MARK: Stopping

    public func stop(_ prompt: ShapeID, at index: Int?) {
        guard let press = presses[prompt], press.isLive else { return }
        for place in press.rows.indices where index == nil || index == place { cancel(place, of: prompt) }
        settle(prompt)
    }

    private func cancel(_ index: Int, of prompt: ShapeID) {
        presses[prompt]?.rows[index].task?.cancel()
        close(index, of: prompt, .stopped)
    }

    /// The app is quitting: every run is stopped, so that none goes on without it.
    private func stopAll() {
        for prompt in Array(presses.keys) { stop(prompt, at: nil) }
    }

    // MARK: Keeping what came

    /// Writes a press's answers as they stand, those still under way as stopped there, which is what they'd be if nothing more came. False where
    /// nothing can be written just now.
    @discardableResult
    private func keep(_ prompt: ShapeID) -> Bool {
        guard let press = presses[prompt], press.rows.contains(where: { $0.request != nil && ($0.kept != nil || !$0.run.text.isEmpty) }) else { return true }
        guard editor.canTransact else { return false }
        let answers = press.rows.map { $0.kept ?? answer(of: $0, .stopped, on: prompt) }, texts = presses[prompt]?.texts ?? [:]
        editor.keepByItself { $0.keep(answers, saying: texts, to: press.turn, of: press.turns) }
        return true
    }

    /// After a run ended: what came is written, and once all have, the board is left to say it from the file.
    private func settle(_ prompt: ShapeID) {
        guard let press = presses[prompt] else { return }
        publish(prompt)
        guard keep(prompt) else {
            _ = editor.scheduler.schedule(after: AnswerStyle.wordsWait) { [weak self] in self?.settle(prompt) }
            return
        }
        guard !press.isLive else { return light(prompt) }
        presses[prompt] = nil
        unsaid.remove(prompt)
        board?.say(nil as TurnRuns?, of: prompt)
        page?.follow(prompt)
        light(prompt)
        announce(press, of: prompt)
    }

    /// One thing said as a press is over, but for one that was only stopped.
    private func announce(_ press: Press, of prompt: ShapeID) {
        let outcomes = press.rows.compactMap(\.kept).filter { !$0.passed }.map(\.outcome)
        guard outcomes.contains(where: { $0 != .stopped }), let record = editor.shape(inFile: prompt) else { return }
        // As the prompt stands: an answer that was cut off is never said to have finished.
        let how = outcomes.allSatisfy { $0 == .finished || $0 == .stopped } ? "finished" : "failed"
        editor.announce("\(editor.registry.title(of: record) ?? PromptCardStyle.label), \(how)")
    }

    // MARK: Telling the board

    private func publish(_ prompt: ShapeID) {
        guard let press = presses[prompt] else { return }
        unsaid.remove(prompt)
        board?.say(TurnRuns(press.turn, press.rows.map(\.run)), of: prompt)
        page?.follow(prompt)
    }

    /// Words come many a second, so those of a moment are drawn together.
    private func publishSoon(_ prompt: ShapeID) {
        unsaid.insert(prompt)
        guard telling == nil else { return }
        telling = editor.scheduler.schedule(after: AnswerStyle.wordsWait) { [weak self] in
            guard let self else { return }
            telling = nil
            for prompt in unsaid { publish(prompt) }
        }
    }

    /// While anything runs: the seconds count on, and what has come is written every few of them.
    private func startTicking() {
        guard ticker == nil else { return }
        ticker = editor.scheduler.schedule(after: AnswerStyle.tick) { [weak self] in
            guard let self else { return }
            ticker = nil
            ticks += 1
            for (prompt, press) in presses where press.isLive {
                if press.rows.contains(where: { Self.counts($0.run.phase) }) { editor.shapesDidChangeLayout([prompt]) }
                if ticks % AnswerStyle.ticksToKeep == 0 { keep(prompt) }
            }
            if presses.values.contains(where: \.isLive) { startTicking() }
        }
    }

    private static func counts(_ phase: PromptRun.Phase) -> Bool {
        switch phase {
        case .thinking, .busy: true
        default: false
        }
    }

    /// A run left the line: those behind it are nearer the front.
    func lineMoved() {
        for (prompt, press) in presses {
            var moved = false
            for (index, row) in press.rows.enumerated() {
                guard let ticket = row.ticket, case .inLine = row.run.phase, let place = line.place(of: ticket) else { continue }
                let phase: PromptRun.Phase = place < RunLine.atATime ? .thinking(since: Date()) : .inLine(place)
                if phase != row.run.phase {
                    presses[prompt]?.rows[index].run.phase = phase
                    moved = true
                }
            }
            if moved { publish(prompt) }
        }
    }

    /// A run whose turn has left its card, however it left, would go on with nowhere to show it and no Stop. Its requests are let go at once,
    /// so that a turn brought straight back comes back stopped; what came is written once nothing is being delivered.
    private func stopGone() {
        for (prompt, press) in presses where press.isLive && card(prompt)?.everyTurn.contains(where: { $0.id == press.turn }) != true {
            for row in press.rows { row.task?.cancel() }
            _ = editor.scheduler.schedule(after: .zero) { [weak self] in
                // Another press may have taken its place meanwhile.
                if self?.presses[prompt]?.turn == press.turn { self?.stop(prompt, at: nil) }
            }
        }
    }

    // MARK: Files that light

    private func watchSelection() {
        withObservationTracking {
            _ = editor.selectedShapeIDs
            _ = editor.focusedPart
            _ = editor.hoveredSpot
        } onChange: { [weak self] in
            MainActor.assumeIsolated {
                _ = self?.editor.scheduler.schedule(after: .zero) {
                    self?.selectionChanged()
                    self?.watchSelection()
                }
            }
        }
    }

    private func selectionChanged() {
        let selected = editor.selectedShapeIDs
        for prompt in lit.union(selected.prefix(16)) { light(prompt) }
        // A turn is lit while the pointer or the keys are on the button that would run from it.
        editor.setNeedsDisplay()
    }

    /// The files a prompt lights, by the rows its card shows: those of the last turn on the side looked at, or of the turn the keys are on, while
    /// a run is under way and while its card is selected.
    private func light(_ prompt: ShapeID) {
        var read: [FileRead] = []
        if presses[prompt] != nil || editor.selectedShapeIDs.contains(prompt), let turns = shown(prompt)?.turns, !turns.isEmpty {
            let thread = ThreadRuns(turns.map { runs(of: $0.id, on: prompt) }, picked: board?.look(of: prompt).picked)
            let focused = editor.focusedPart?.id as? String
            let index = turns.firstIndex { [ThreadPlace.you($0.id).press, ThreadPlace.claude($0.id).press].contains(focused) }
                ?? thread.visible.last ?? turns.count - 1
            let all = thread.runs[index], one = all.count == 1 ? 0 : thread.reads[index]
            if let one {
                let before = thread.before(index, one)
                read = (before.map { all[one].shown(after: $0) } ?? all[one]).read
            } else {
                read = all.flatMap(\.read)
            }
        }
        let files = Set(read.filter(\.wasGiven).compactMap(\.file))
        if files.isEmpty { lit.remove(prompt) } else { lit.insert(prompt) }
        board?.say(reading: files, by: prompt)
    }
}

extension PromptRunner: EditorService {
    public func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        stopGone()
        for prompt in editor.selectedShapeIDs.prefix(16) where changes.changed.contains(prompt) && !changes.moved.contains(prompt) { light(prompt) }
    }

    public func boardDidSettle(_ change: BoardChange, in editor: CanvasEditor) {
        if change.isFileReplaced { stopGone() }
    }
}

/// What shows a prompt's answers as they come, beside its card.
@MainActor
protocol AnswerPage: AnyObject {
    func follow(_ prompt: ShapeID)
    /// A turn was sent, or asked again: `run` is the first of its runs that was.
    func asked(_ prompt: ShapeID, turn: PartID, run: Int)
    /// Its button was pressed with something in the way.
    func refused(_ prompt: ShapeID)
}
