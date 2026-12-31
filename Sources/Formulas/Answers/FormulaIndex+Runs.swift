import AppKit
import Canvas
import Geometry
import Queries
import Topology

// Keeping the answers as the file changes. A commit, the edges it changed and the names it changed are gathered (`inbox`), and
// once every service has the change the graph takes them in and runs: here for up to a millisecond, which is all most changes need,
// so an answer stands in the frame the change is drawn in. What is left goes off the main actor: the graph is handed over whole,
// with the file as it is then, and comes home with what came of it. A change that comes meanwhile stops that run and calls the
// graph home, which has lost nothing it did. Answers land a few at a time, what is in view first.

/// How long the main actor gives formulas at once, and what it waits for. In the thread's own time but for `rest`.
enum FormulaBudget {
    /// A run on the main actor, after a change.
    static let here: UInt64 = 1_000_000
    /// Answers landing, with what hears of them, before the next frame has its turn.
    static let slice: UInt64 = 4_000_000
    /// A run off the main actor that takes longer than this waits for a rest in the changes: a key typed every tenth of a second
    /// would have each thrown away before it ended.
    static let long: UInt64 = 50_000_000
    static let rest: Duration = .milliseconds(150)
}

extension FormulaIndex: EditorService {
    public func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) { take(changes) }

    /// Asked for here and not as the change is heard, so what others ask to be told once it has settled (a plugin whose names it
    /// changed) comes first.
    public func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) { goOnceSettled() }

    /// Another board shown changes nothing; another file does.
    public func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) { if change.isFileReplaced { takeWholeFile() } }

    public func boardDidSettle(_ change: BoardChange, in editor: CanvasEditor) { if change.isFileReplaced { goOnceSettled() } }
}

extension FormulaIndex {
    func start(in editor: CanvasEditor) {
        following = editor.topology?.follow { [weak self] in self?.edgesChanged($0) }
        editor.queries?.onLiveValuesMoved { [weak self] in self?.liveValuesMoved($0.keys) }
        guard !answersAtOnce else { return }
        settling = editor.topology?.keepsSettling(edges: false, feedsChecks: true) { [weak self] in self?.isBusy ?? false }
        hear(.NSCalendarDayChanged, of: .default)
        hear(.NSSystemTimeZoneDidChange, of: .default)
        hear(NSWorkspace.didWakeNotification, of: NSWorkspace.shared.notificationCenter)
        _ = editor.scheduler.schedule(after: .zero) { [weak self] in self?.goOnceSettled() }
    }

    private func hear(_ name: Notification.Name, of center: NotificationCenter) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dayMayHaveChanged() }
        }))
    }

    /// It may be another day: what says `today` is worked out again if it is.
    public func dayMayHaveChanged() {
        letGoAtOnce()
        goOnceSettled()
    }

    /// What a property's answers are judged by (`FormulaTarget.problem(with:in:)`) has changed with no commit to the shapes that have one:
    /// said by the plugin that owns the property, once it has the change. Every answer that fills a property is judged again.
    public func targetsDidChange() {
        letGoAtOnce()
        inbox.hasMovedTargets = true
        goOnceSettled()
    }

    /// What a query word's fact says (`QueryFileFact`) has moved with no commit: said by the plugin that keeps it, once it has the change.
    /// What reads such a word is worked out again.
    public func factsDidChange() {
        letGoAtOnce()
        goOnceSettled()
    }

    /// Whether something is still being worked out, or is worked out and has not landed.
    public var isBusy: Bool { isGoing || rest != nil || hasNewNames || !inbox.isEmpty || !landing.isEmpty || graph?.isLeft ?? true }

    /// Whether the file has had a formula; yes while nobody can say, a run having its graph.
    public var hasFormulas: Bool { graph.map { $0.formulas.count > 0 } ?? true }

    // MARK: Hearing the file

    /// Nothing that was read or found where nothing lands later is to go by any longer.
    func letGoAtOnce() {
        fileAtOnce = nil
        if answersAtOnce { slipsFound = [:] }
    }

    private func edgesChanged(_ change: TopologyChange) {
        letGoAtOnce()
        inbox.ends.merge(change.touchedByType) { $0.union($1) }
        switch change.cause {
        // Taken in with the commit's other changes.
        case .commit: break
        case .rebuild: takeWholeFile()
        // It comes by itself, and its other followers have still to hear of it.
        case .provide: later { $0.goOnceSettled() }
        }
    }

    /// Next turn; now where no other comes. No timer: whoever waits for the edges to settle (an agent, a test whose clock stands
    /// still) waits for this too.
    private func later(_ body: @escaping @MainActor (FormulaIndex) -> Void) {
        if answersAtOnce { return body(self) }
        Task { @MainActor [weak self] in if let self { body(self) } }
    }

    private func take(_ changes: ChangeSet) {
        letGoAtOnce()
        if changes.replacedDocument { return takeWholeFile() }
        guard let file else { return }
        // A drag says so many times a second, and few formulas go by where shapes are.
        if !changes.moved.isEmpty, graph?.roaming.isEmpty != true { inbox.moved.formUnion(changes.moved) }
        for id in changes.edited.union(changes.elsewhere).union(changes.removed) {
            fileNamesRead = nil
            calledWritten.insert(id)
            inbox.written.insert(id)
            let now = file.record(id), before = changes.before(id)
            if changes.elsewhere.contains(id) || now?.kind != before?.kind || now?.container != before?.container || now?.stackingKey != before?.stackingKey {
                inbox.placed.insert(id)
            }
            if let now {
                bringBack(id)
                noteTyped(on: now)
            } else {
                forget(id)
            }
            noteTitle(of: id)
        }
    }

    private func takeWholeFile() {
        inbox = FormulaChange()
        inbox.isWholeFile = true
        fileNamesRead = nil
        calledRead = nil
        guard let file else { return }
        for id in Array(shown.keys) where file.record(id) == nil { forget(id) }
        for id in Array(gone.keys) where file.record(id) != nil { bringBack(id) }
        for id in Array(shown.keys) { if let record = file.record(id) { noteTyped(on: record) } }
        for id in Array(named.keys) { noteTitle(of: id) }
    }

    /// A shape that has gone has no answers from the commit on.
    private func forget(_ id: ShapeID) {
        let waiting = landing.removeValue(forKey: id), before = shown.removeValue(forKey: id)
        if let last = waiting ?? before { gone[id] = last }
        guard let before else { return }
        note(of: id, from: before, to: nil)
    }

    private func bringBack(_ id: ShapeID) {
        guard let last = gone.removeValue(forKey: id), !last.slots.isEmpty else { return }
        shown[id] = last
        note(of: id, from: nil, to: last)
        untold[id, default: []].formUnion(last.slots.keys)
    }

    /// What is typed stands over an answer, or no longer does, from the commit on, whatever is still being worked out.
    private func noteTyped(on record: AnyShapeRecord) {
        guard let before = shown[record.id] else { return }
        lookForTyped(on: record)
        let changed = shown[record.id]?.changes(from: before) ?? []
        if !changed.isEmpty { untold[record.id, default: []].formUnion(changed) }
    }

    /// A shape that others say they wait for, or go round with, may be called something else. One that has gone is named by nothing
    /// once what read it is worked out again.
    private func noteTitle(of id: ShapeID) {
        guard let before = named[id], file?.record(id) != nil else { return }
        let title = title(of: id)
        guard title != before.title else { return }
        named[id]?.title = title
        for shape in before.by {
            guard let slots = shown[shape]?.slots.filter({ $0.value.names(id) }), !slots.isEmpty else { continue }
            untold[shape, default: []].formUnion(slots.keys)
        }
    }

    private func lookForTyped(on record: AnyShapeRecord) {
        guard let slots = shown[record.id]?.slots else { return }
        for (name, slot) in slots {
            let isTyped = held(in: name, on: record) != nil
            if isTyped != slot.isTyped { shown[record.id]?.slots[name]?.isTyped = isTyped }
        }
    }

    // MARK: Going

    /// Goes on once the change being delivered has settled, every service having it; at once outside a delivery.
    func goOnceSettled() {
        guard !isGoing, let editor else { return }
        isGoing = true
        editor.onceSettled { [weak self] in
            guard let self else { return }
            isGoing = false
            if answersAtOnce { tellWhatMayHaveMoved() } else { go() }
        }
    }

    /// Takes in what has changed and works out what that marks: here first, then off the main actor.
    private func go() {
        guard let graph else {
            // The run that has it stops, and comes home.
            away?.cancel()
            return tell(takeUntold())
        }
        guard let editor, editor.queries != nil, editor.topology != nil else { return }
        take(into: graph)
        let isLeft = isLeft(of: graph) && runHere(graph), findings = graph.takeFindings()
        rest?.cancel()
        rest = nil
        if isLeft {
            if lastAway > FormulaBudget.long, graph.asks.isEmpty {
                rest = editor.scheduler.schedule(after: FormulaBudget.rest) { [weak self] in
                    self?.rest = nil
                    self?.send()
                }
            } else {
                send()
            }
        }
        land(findings)
    }

    /// Whether the graph has something to do: what it has been told, or another day.
    private func isLeft(of graph: FormulaGraph) -> Bool { graph.isLeft || graph.dayRead != today() }

    /// Hands the graph what it has not been told.
    private func take(into graph: FormulaGraph) {
        takeNames()
        if let editor, facts.moved(in: editor) {
            inbox.hasMovedFacts = true
            facts = QueryFactsRead()
            letGoAtOnce()
        }
        if !inbox.isEmpty {
            graph.inbox.add(inbox)
            inbox = FormulaChange()
        }
        graph.asks += asks
        asks = []
    }

    /// The file as a run reads it; nil for one that is being closed.
    private func fileNow() -> FormulaFile? {
        guard let file, let reader = try? editor?.queries?.reader(noting: facts) else { return nil }
        return FormulaFile(reader: reader, today: today(), size: file.shapeCount)
    }

    /// Runs for as long as the main actor has for it. Whether something is left.
    private func runHere(_ graph: FormulaGraph) -> Bool {
        guard let file = fileNow() else { return false }
        graph.file = file
        defer {
            graph.file = nil
            noteWork(of: graph)
        }
        let limit = limit(RunLimit(time: FormulaBudget.here))
        while let pause = graph.run(limit) {
            switch pause {
            case .told: tell(graph.takeTold())
            // Names are said at once. What a reader waits for may be long, and is asked for a little at a time, from off here.
            case .question where !graph.questions.isReaderWaiting: answerQuestions(of: graph)
            case .question, .time, .stopped:
                tell(graph.takeTold())
                return true
            }
        }
        return false
    }

    /// What a run may take, or less where a test cuts it short.
    private func limit(_ limit: RunLimit) -> RunLimit {
        #if DEBUG
        return limit.cut(after: cutsRuns?())
        #else
        return limit
        #endif
    }

    private func answerQuestions(of graph: FormulaGraph) {
        let questions = graph.questions
        graph.questions = FormulaQuestions()
        graph.inbox.add(say(questions))
    }

    /// What the graph asked of the main actor, as a change it takes in.
    private func say(_ questions: FormulaQuestions) -> FormulaChange {
        var said = FormulaChange()
        for key in questions.keys { said.names[key] = tellNames(of: key) ?? FormulaNames() }
        if questions.isAskingGivers { takeGivers(into: &said) }
        return said
    }

    private func noteWork(of graph: FormulaGraph) {
        #if DEBUG
        work.add(graph.work)
        graph.work = FormulaWork()
        #endif
    }

    // MARK: Off the main actor

    /// What is handed from the main actor to a run off it and back, whole: one of them has it at a time.
    private struct Luggage<Content>: @unchecked Sendable { let content: Content }

    /// Hands the graph over to a run off the main actor, with the file as it is now.
    private func send() {
        guard let graph else { return }
        // After a rest there may be something it has not been told, and the file says it already.
        take(into: graph)
        guard let file = fileNow() else { return }
        self.graph = nil
        let luggage = Luggage(content: (graph: graph, file: file)), limit = limit(RunLimit(isStopped: { Task.isCancelled }))
        away = Task.detached(priority: .userInitiated) { [weak self] in
            let (graph, file) = luggage.content
            var spent: UInt64 = 0
            run: while true {
                let start = threadTime()
                graph.file = file
                let pause = graph.run(limit)
                graph.file = nil
                spent += threadTime() - start
                switch pause {
                case .told:
                    await self?.tell(graph.takeTold())
                case .question:
                    let questions = graph.questions
                    graph.questions = FormulaQuestions()
                    if !questions.keys.isEmpty || questions.isAskingGivers {
                        guard let said = await self?.say(questions) else { return }
                        graph.inbox.add(said)
                    }
                    if questions.isReaderWaiting {
                        // It throws where it was stopped, or the editor has gone: whoever is home sees what is left.
                        do { try await file.reader.answer() } catch { break run }
                    }
                case .time, .stopped, nil:
                    break run
                }
            }
            let findings = graph.takeFindings(), took = spent
            await self?.comeHome(Luggage(content: graph), with: findings, after: took)
        }
    }

    /// The graph is back. What has come meanwhile, and what it was stopped in, goes on from here.
    private func comeHome(_ luggage: Luggage<FormulaGraph>, with findings: FormulaFindings, after time: UInt64) {
        guard editor != nil else { return tellNobodyLeft() }
        let graph = luggage.content
        self.graph = graph
        away = nil
        lastAway = time
        noteWork(of: graph)
        // What it was stopped after, and not what nobody waits for any more.
        tell(graph.takeTold())
        dropForgotten(of: graph)
        // Read before anybody is told what has come: what they do in answer may send the graph away again.
        let isLeft = isLeft(of: graph)
        land(findings)
        if hasNewNames || !inbox.isEmpty || !asks.isEmpty || isLeft { goOnceSettled() }
    }

    // MARK: Landing

    /// What came of a run lands: as much as there is time for in this turn, and the rest a turn at a time, what is in view first.
    private func land(_ findings: FormulaFindings) {
        var slots = takeUntold()
        for (giver, now) in findings.slips {
            let before = slips[giver] ?? [:]
            let changed = Set(before.keys).union(now.keys).filter { before[$0] != now[$0] }
            if !changed.isEmpty { slots[giver, default: []].formUnion(changed) }
            slips[giver] = now.isEmpty ? nil : now
        }
        if !findings.answers.isEmpty {
            if landing.isEmpty { landing = findings.answers } else { landing.merge(findings.answers) { $1 } }
            landingOrder = orderToLandIn()[...]
        }
        guard landSome(saying: slots), !isLanding else { return }
        isLanding = true
        // From off the main actor, a turn at a time: drawing and the person's keys come in between.
        Task.detached(priority: .userInitiated) { [weak self] in while await self?.landMore() == true {} }
    }

    private func takeUntold() -> [ShapeID: Set<String>] {
        defer { untold = [:] }
        return untold
    }

    private func landMore() -> Bool {
        isLanding = editor != nil && landSome()
        return isLanding
    }

    private func orderToLandIn() -> [ShapeID] {
        guard landing.count > 64, let editor, !editor.drawsSkeletons else { return Array(landing.keys) }
        let view = editor.camera.toWorld(CGRect(origin: .zero, size: editor.viewportSize))
        let first = editor.paintOrder(in: view).map(\.id).filter { landing[$0] != nil }, inView = Set(first)
        return first + landing.keys.filter { !inView.contains($0) }
    }

    /// Lands as many as there is time for, telling who shows them. Whether some are left.
    private func landSome(saying said: [ShapeID: Set<String>] = [:]) -> Bool {
        let start = threadTime()
        var slots = said, count = 32
        repeat {
            var taken = 0
            while taken < count, let id = landingOrder.popFirst() {
                guard let answers = landing.removeValue(forKey: id) else { continue }
                taken += 1
                let changed = put(answers, on: id)
                if !changed.isEmpty { slots[id, default: []].formUnion(changed) }
            }
            tell(slots)
            slots = [:]
            let spent = threadTime() - start
            guard spent < FormulaBudget.slice else { break }
            // As many more as what is left holds, at what these took each.
            count = min(count * 4, Int(FormulaBudget.slice - spent) * max(taken, 1) / max(Int(spent), 1))
        } while !landing.isEmpty && count > 0
        return !landing.isEmpty
    }

    /// Puts what a shape's formulas came to in place of what they had: which slots are not what they were.
    private func put(_ answers: ShapeAnswers, on id: ShapeID) -> Set<String> {
        guard let record = file?.record(id) else {
            // It has gone since, unless the graph has it already that it has.
            gone[id] = answers.slots.isEmpty ? nil : answers
            return []
        }
        let before = shown[id]
        shown[id] = answers.slots.isEmpty ? nil : answers
        // And something may have been typed since.
        lookForTyped(on: record)
        let now = shown[id], changed = (now ?? ShapeAnswers()).changes(from: before)
        if !changed.isEmpty { note(of: id, from: before, to: now) }
        return changed
    }

    /// Keeps on which shapes a slip of their giver's formula was found, and which shapes theirs name.
    private func note(of id: ShapeID, from before: ShapeAnswers?, to now: ShapeAnswers?) {
        for (key, _) in Self.slips(in: before) { slipsFound[key]?[id] = nil }
        for (key, slip) in Self.slips(in: now) { slipsFound[key, default: [:]][id] = slip }
        let nowNamed = now?.named ?? []
        for shape in before?.named ?? [] where !nowNamed.contains(shape) {
            named[shape]?.by.remove(id)
            if named[shape]?.by.isEmpty == true { named[shape] = nil }
        }
        for shape in nowNamed {
            if named[shape] == nil { named[shape] = Named(title: title(of: shape)) }
            named[shape]?.by.insert(id)
        }
    }

    private static func slips(in answers: ShapeAnswers?) -> [(GiverSlot, FormulaProblem)] {
        guard let answers else { return [] }
        return answers.slots.flatMap { name, slot in
            slot.layers.compactMap { layer in
                guard case .waits(let trouble)? = layer.outcome, layer.source == .giver(trouble.shape), trouble.slot == name, let slip = trouble.problem else { return nil }
                return (GiverSlot(giver: trouble.shape, slot: name), slip)
            }
        }
    }

    /// Says what landed, and when there is something to wait for and there no longer is.
    private func tell(_ moved: [ShapeID: Set<String>]) {
        let slots = ofThoseThere(moved), isSettled = !isBusy
        if slots.values.contains(where: { $0.contains(FormulaNames.titleSlot) }) { calledRead = nil }
        if !slots.isEmpty || isSettled != hasToldSettled {
            hasToldSettled = isSettled
            let change = FormulaAnswersChange(slots: slots, isSettled: isSettled)
            for body in listeners { body(change) }
        }
        if isSettled { editor?.topology?.settleSourceChanged() }
    }

    /// Whoever keeps something of a shape lets go of it as the shape goes, and is told no more of it.
    private func ofThoseThere(_ slots: [ShapeID: Set<String>]) -> [ShapeID: Set<String>] {
        guard !slots.isEmpty, let file else { return [:] }
        return slots.filter { file.record($0.key) != nil }
    }

    // MARK: Where nothing lands

    /// Works out what a shape's formulas come to, with what they need and nothing else, here and now.
    func workedOut(_ id: ShapeID) -> ShapeAnswers? {
        let answers = atOnce { graph in
            let shape = graph.shape(id)
            return graph.run(for: { graph.formulaNodes(of: shape) }, .none)
        } then: { graph in graph.answers(of: graph.shape(id)) }
        for (key, slip) in Self.slips(in: answers) { slipsFound[key, default: [:]][id] = slip }
        return answers
    }

    /// What is wrong with a giver's formula before any shape is asked, here and now.
    func slipWorkedOut(of giver: ShapeID, _ slot: String) -> FormulaProblem? {
        atOnce { graph in
            graph.run(for: { graph.checks(of: giver) }, .none)
        } then: { graph in graph.slips(of: giver)[slot] } ?? nil
    }

    /// Runs the graph to the end of what `run` asks of it, whatever that takes, and reads something off it.
    func atOnce<Result>(_ run: (FormulaGraph) -> Pause?, then read: (FormulaGraph) -> Result) -> Result? {
        // Something it asks on the way (a title made of a shape's values) may ask here in turn, and finds nothing worked out.
        guard let graph else { return nil }
        self.graph = nil
        defer { self.graph = graph }
        take(into: graph)
        guard let file = fileAtOnce ?? fileNow() else { return nil }
        fileAtOnce = file
        graph.file = file
        defer {
            graph.file = nil
            noteWork(of: graph)
        }
        while let pause = run(graph) {
            guard pause == .question else { break }
            let isReaderWaiting = graph.questions.isReaderWaiting
            answerQuestions(of: graph)
            if isReaderWaiting { file.reader.answerNow() }
        }
        return read(graph)
    }

    /// Names the shapes whose answers the last changes may have moved, for whoever asked for one and would ask again.
    private func tellWhatMayHaveMoved() {
        let slots = ofThoseThere(atOnce { $0.mark(.none) } then: { $0.takeMayHaveMoved() } ?? [:])
        guard !slots.isEmpty else { return }
        let change = FormulaAnswersChange(slots: slots, isSettled: true)
        for body in listeners { body(change) }
    }
}
