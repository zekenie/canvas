import Canvas
import Observation
import Publishing
import Queries
import QueryTranslation
import QueryLanguage
import TableOfContents
import Topology

// What a dynamic reference stands for: what its query finds, asked of the engine on the main
// actor's behalf and answered off it, and handed to Topology (`provide`), which forwards arrows into
// the pill to each shape it stands for. The answer is a function of the records alone (the query
// runs on the recorded view, with a plan that reads only the file), so the order references are
// answered in never matters and nothing is asked twice for one change.

/// How a query's answer went for a dynamic reference, as far as its last answer for the question
/// its record asks now says.
public enum ReferenceStatus: Equatable, Sendable {
    /// No engine to ask (`QueriesPlugin` isn't installed): it never finds anything.
    case unavailable
    /// Its words are being turned into a query (waiting for the person to stop typing, then the
    /// model's call): it stands for nothing yet.
    case interpreting
    /// Asked, or about to be, and not answered yet; `slow` once the answer has been out longer than
    /// `ReferenceStyle.findingDelay`, so a quick one never shows as being looked for.
    case finding(slow: Bool)
    /// What it found: the matches it was given, in file order, and how many there were in all.
    case answered(QueryMatches)
    /// The query was refused (a title no shape has, a word that reads what the person is doing):
    /// it stands for nothing, and this says why, in the engine's words.
    case refused(String)
    /// The answer didn't come: it can be asked again (`retry`).
    case failed(ReferenceFailure)
}

/// Why a dynamic reference's answer didn't come: the query ran too long, or its words weren't turned
/// into a query.
public enum ReferenceFailure: Equatable, Sendable {
    /// The query ran past the engine's deadline.
    case tooSlow
    /// Not signed in to Claude, or the sign-in was refused: Settings is where that's mended.
    case notSignedIn
    case keyRejected
    /// The model failed in a way asking again may mend, in its own words ("Rate limited", "Can’t
    /// reach Anthropic", "Timed out").
    case model(String)
    /// The model declined, or said no query can ask that.
    case noQuery
    /// The model's query, and its second, were refused.
    case unusable
    /// They were refused for a title no shape has.
    case unknownTitle(String)

    /// What the Query section says of it: a translation's failures in the words every host of words says
    /// (`InterpretationWords`).
    @MainActor public var message: String {
        switch self {
        case .tooSlow: ReferenceStyle.tooSlow
        case .notSignedIn: InterpretationWords.notSignedIn
        case .keyRejected: InterpretationWords.keyRejected
        case .model(let message): message
        case .noQuery: InterpretationWords.noQuery
        case .unusable: InterpretationWords.unusable
        case .unknownTitle(let title): InterpretationWords.noShapeCalled(title)
        }
    }

    /// What a person can do about it: Settings where a key is missing, else ask again.
    public var action: ReferenceStatusLine.Action { self == .notSignedIn || self == .keyRejected ? .openSettings : .retry }
}

/// What ReferenceState keeps for each dynamic reference (one whose record holds a query), on any
/// board the app can show.
struct Finding {
    /// The question its record asks now: its query and whether it wants every match.
    var key: ForwardingKey
    var all: Bool
    /// How the last answer to `key` went; nil while none has come (or after the key changed with no
    /// answer kept for the new one).
    var outcome: ReferenceStatus?
    /// The revision of the latest answer that landed, per key: one older than it is stale. Per key, so
    /// an older answer to the other question (an All toggled back) isn't taken for a stale one.
    var applied: [ForwardingKey: Int] = [:]
    /// The question a batch out asked for it, and the revision it was asked at.
    var asked: ForwardingKey?
    /// Whether its answer may be out of date: asked at the next batch.
    var dirty = true
    /// The colors its last answer is drawn in (`ReferenceState.answerColors`): the first match's, or the one every match shares;
    /// nil for none. Kept while the question changes, so a pill looked for again keeps the color of its last answer, dimmed.
    var colors: PillColors?
    /// The matches `colors` were worked out from (at most `ReferenceStyle.sharedColorMost`; none past it, where the pill is gray
    /// whatever they hold), so a commit that changes one of them says the colors may be out of date (`colorsStale`) and a commit that
    /// changes none costs nothing of them.
    var colorSources: Set<ShapeID> = []
    var colorsStale = false
}

/// What came back for one reference of a batch.
enum Landed {
    case matches(QueryMatches)
    /// Refused, in the engine's words (or the gate's): no matches.
    case refused(String)
    case failed(ReferenceFailure)
    /// Cancelled, or the file closing: asked again at the next batch, if there is one.
    case askAgain

    init(_ result: Result<QueryMatches, QueryError>) {
        switch result {
        case .success(let matches): self = .matches(matches)
        case .failure(let error):
            switch error.reason {
            case .tooSlow: self = .failed(.tooSlow)
            case .cancelled, .boardClosed: self = .askAgain
            default: self = .refused(error.message)
            }
        }
    }
}

/// One answer kept, per reference and key: what undo, redo and an All toggled back show at once.
struct RememberedAnswer {
    let key: ForwardingKey
    let matches: QueryMatches
}

/// What a reference's kept answers are: the last `ReferenceStyle.answersKept`, newest last, and when
/// the reference was last landed or used (`ReferenceState.memoClock`).
struct Memo {
    var answers: [RememberedAnswer] = []
    var used = 0

    /// How many shapes its answers name between them.
    var ids: Int { answers.reduce(0) { $0 + $1.matches.ids.count } }
}

/// Which references' answers changed, for SwiftUI: reading a reference's revision observes it alone,
/// as Topology's per-shape revisions are observed.
@Observable
@MainActor
final class AnswerRevisions {
    @ObservationIgnored private var revisions: [ShapeID: Int] = [:]

    func read(_ id: ShapeID) -> Int {
        access(keyPath: \.[revision: id])
        return revisions[id] ?? 0
    }

    func bump(_ id: ShapeID) {
        withMutation(keyPath: \.[revision: id]) { revisions[id, default: 0] += 1 }
    }

    /// Only a key: one key path per reference.
    private subscript(revision id: ShapeID) -> Int { revisions[id] ?? 0 }
}

extension ReferenceState {
    /// The key Topology forwards a reference's provided answer under: its query and its flag, so
    /// either changing asks again (`standsIn`'s forwarding uses the same).
    public nonisolated static func key(query: String, all: Bool) -> ForwardingKey { ForwardingKey("\(query)\u{1F}\(all)") }

    // MARK: What a dynamic reference found

    /// How the query of the reference `id` was answered for the question its record asks now, observed
    /// (a SwiftUI view reading it draws again when it changes); nil for a reference with no query.
    public func status(of id: ShapeID) -> ReferenceStatus? {
        _ = answered.read(id)
        return answer(of: id)
    }

    /// The same, without observing it: what a render reads, for every dynamic pill in view.
    func answer(of id: ShapeID) -> ReferenceStatus? {
        guard let finding = dynamic[id] else { return interpretationStatus(of: id) }
        guard editor.queries != nil else { return .unavailable }
        return finding.outcome ?? .finding(slow: isSlow && finding.asked != nil)
    }

    /// The references with a query, on every board the app can show.
    public var dynamicReferences: Set<ShapeID> { Set(dynamic.keys) }

    /// Whether answers are still on their way: a wait armed, a hop to answer at once, or a batch out.
    /// What Topology's settling asks (`keepsSettling`).
    public var isFinding: Bool { debounce != nil || hop != nil || batch != nil }

    /// Asks again (Retry, after the query ran too long, or the words weren't turned into a query).
    public func retry(_ id: ShapeID) {
        guard dynamic[id] != nil else { return retryInterpretation(id) }
        dynamic[id]?.dirty = true
        dynamic[id]?.outcome = nil
        answered.bump(id)
        layOutMirrors(among: [id])
        answerSoon()
    }

    // MARK: Hearing commits

    /// Keeps the file's dynamic references from a commit, and says when to ask: a reference whose
    /// own question changed (its query or its flag, a gesture or an undo) at once, showing an answer
    /// kept for it first; any other change but moves after `ReferenceStyle.settle` of quiet, every
    /// dynamic reference. A commit that only moved shapes costs one test.
    /// (The test for a commit that only moved shapes is `documentDidChange`'s, before this.)
    /// `touched` is the references the commit touched, each once, as they are now, nil for one that went
    /// (`referencesTouched(by:)`): any other shape it touched asks nothing of its own, and is one of
    /// the others.
    func hearDynamic(_ changes: ChangeSet, touched: [ShapeID: AnyShapeRecord?]) {
        if changes.replacedDocument { return rebuildDynamic() }
        noteColorSources(changes)
        waitsForShownValues = 0
        var own: Set<ShapeID> = []
        for (id, record) in touched where noteDynamic(id, record) { own.insert(id) }
        // Each shape the commit names, as often as it names it, that isn't a reference whose own
        // question changed: a reference named twice is one of the others the second time.
        let named = changes.added.count + changes.changed.count - changes.moved.count + changes.removed.count + changes.elsewhere.count
        let others = changes.reordered || !changes.boardsAdded.isEmpty || !changes.boardsRemoved.isEmpty || named > own.count
        if !own.isEmpty { answerSoon() }
        if others, !dynamic.isEmpty {
            // Every one may be out of date: said once, so the commit costs O(1) however many there are.
            everyDirty = true
            armDebounce()
        }
    }

    /// Reads the reference `id` again (on any board the app can show): whether its own question changed (it has a
    /// query whose key isn't the one kept, or it came or went). A shape that isn't a reference with a
    /// query, and wasn't one, changed nothing of its own.
    private func noteDynamic(_ id: ShapeID, _ record: AnyShapeRecord?) -> Bool {
        let props = record?.typed(as: Reference.self)?.props
        guard let props, props.target == nil, let query = props.query else {
            guard dynamic.removeValue(forKey: id) != nil else { return false }
            answered.bump(id)
            return true
        }
        let key = Self.key(query: query, all: props.all)
        if dynamic[id]?.key == key { return false }
        var finding = dynamic[id] ?? Finding(key: key, all: props.all)
        finding.key = key
        finding.all = props.all
        finding.dirty = true
        finding.outcome = remembered(key, for: id).map { .answered($0.matches) }
        if case .answered(let matches)? = finding.outcome { takeColors(&finding, from: matches) }
        dynamic[id] = finding
        answered.bump(id)
        return true
    }

    /// Every dynamic reference of the file, read afresh (a file or board put in place), asked at once:
    /// those Topology keeps (on a board the app can show), the only ones an answer is taken for.
    func rebuildDynamic() {
        let before = Set(dynamic.keys)
        dynamic = [:]
        memo = [:]
        memoIDs = 0
        let file = editor.file, topology = editor.topology
        // The mirrors too, in the same pass: what each shows is laid out afresh, with the file.
        mirrorIDs = []
        mirrorShows = [:]
        func scan(_ document: CanvasDocument) {
            for record in document.shapes where record.kind == Reference.kind && (topology.map { Self.isReference(record.id, in: $0) } ?? false) {
                guard let props = record.typed(as: Reference.self)?.props else { continue }
                if props.look == .mirror { mirrorIDs.insert(record.id) }
                guard props.target == nil, let query = props.query else { continue }
                dynamic[record.id] = Finding(key: Self.key(query: query, all: props.all), all: props.all)
            }
        }
        for board in file.everyBoard { scan(file[board]) }
        for id in before.union(dynamic.keys) { answered.bump(id) }
        if !dynamic.isEmpty { answerSoon() }
    }

    /// Editing ended: a reference held back while it was typed into is asked now.
    func editingEnded(_ id: ShapeID) {
        if dynamic[id]?.dirty == true { answerSoon() }
    }

    // MARK: When to ask

    /// Waits `ReferenceStyle.settle` of quiet (each commit waits again), then asks.
    private func armDebounce() {
        debounce?.cancel()
        debounce = editor.scheduler.schedule(after: ReferenceStyle.settle) { [weak self] in
            guard let self, !isEditorGone else { return }
            debounce = nil
            ask()
        }
    }

    /// Asks again, as after a commit, the references whose questions test a value that moved with none (what a formula came to).
    private func hearShownValues(of queries: QueryState) {
        guard !hearsShownValues else { return }
        hearsShownValues = true
        queries.onShownValuesMoved { [weak self] reads in
            guard let self else { return }
            let moved = dynamic.keys.filter { id in self.editor.shape(inFile: id)?.typed(as: Reference.self)?.props.query.map(reads) ?? false }
            for id in moved { dynamic[id]?.dirty = true }
            guard !moved.isEmpty else { return }
            if debounce == nil { waitsForShownValues += 1 }
            if waitsForShownValues <= ReferenceStyle.asksForShownValues { armDebounce() }
        }
    }

    /// A hop of the scheduler, then asks: never while a commit is being heard (Topology takes no
    /// answer then). Kept answers are shown first, in the hop.
    private func answerSoon() {
        guard hop == nil else { return }
        hop = editor.scheduler.schedule(after: .zero) { [weak self] in
            guard let self, !isEditorGone else { return }
            hop = nil
            provideRemembered()
            ask()
        }
    }

    /// Gives Topology the answers kept for the questions references ask now that it doesn't hold
    /// (an undo, a redo, an All toggled back): exempt from the stale rule, since each is what was
    /// answered for that very question, and asked again by the batch that follows.
    private func provideRemembered() {
        guard let topology = editor.topology else { return }
        var answers: [ShapeID: ProvidedForwarding] = [:]
        for (id, finding) in dynamic {
            guard case .answered(let matches)? = finding.outcome, topology.forwarding(of: id) == .pending else { continue }
            answers[id] = ProvidedForwarding(key: finding.key, shapes: stoodFor(matches, all: finding.all), revision: matches.revision)
        }
        if !answers.isEmpty { deliver(answers, changed: Set(answers.keys)) }
    }

    // MARK: Asking

    /// One batch for every dirty dynamic reference not being typed into, on one snapshot of the file:
    /// each asked on the recorded view (what direct references forward, never another's answer),
    /// admitting public shapes alone, first-match ones for eight (what All would add, for the panel),
    /// all-match ones for every match. A query that can't be read, or reads what the person is doing,
    /// isn't asked: it's refused at once. A batch already out is let go of, and what it asked asked again.
    func ask() {
        debounce?.cancel()
        debounce = nil
        if let batch {
            batch.cancel()
            self.batch = nil
            for (id, finding) in dynamic where finding.asked != nil {
                dynamic[id]?.asked = nil
                dynamic[id]?.dirty = true
            }
        }
        guard let queries = editor.queries else {
            for id in dynamic.keys { dynamic[id]?.dirty = false }
            everyDirty = false
            settled()
            return
        }
        hearShownValues(of: queries)
        let editing = editor.editingShapeID
        var asked: [(id: ShapeID, key: ForwardingKey)] = [], requests: [QueryMatchRequest] = []
        var refusals: [ShapeID: Landed] = [:]
        let every = everyDirty
        everyDirty = false
        if every, let editing, dynamic[editing] != nil { dynamic[editing]?.dirty = true }
        for (id, finding) in dynamic where (finding.dirty || every) && id != editing {
            dynamic[id]?.dirty = false
            // Topology takes no answer for a reference on a board the app can't show.
            guard let props = editor.shape(inFile: id)?.typed(as: Reference.self)?.props, let query = props.query else { continue }
            do throws(QueryError) {
                _ = try queries.checkStored(query)
            } catch {
                refusals[id] = .refused(error.message)
                continue
            }
            asked.append((id, finding.key))
            dynamic[id]?.asked = finding.key
            requests.append(request(query, all: finding.all))
        }
        if !refusals.isEmpty { land(refusals.compactMap { id, refusal in dynamic[id].map { (id, $0.key, refusal) } }, revision: editor.revision) }
        guard !requests.isEmpty else { return settled() }
        let revision = editor.revision
        isSlow = false
        slowTimer?.cancel()
        slowTimer = editor.scheduler.schedule(after: ReferenceStyle.findingDelay) { [weak self] in
            guard let self, batch != nil else { return }
            slowTimer = nil
            isSlow = true
            for (id, finding) in dynamic where finding.asked != nil && finding.outcome == nil { answered.bump(id) }
        }
        // The batch holds the state across neither wait, checking it between them: the state is its
        // editor's service, holding the editor unowned, and goes with it while a batch is out (its
        // deinit stopping the batch and the waits). Held across the second wait, it outlived the editor,
        // and its landing and its wait for quiet then read the editor gone.
        batch = Task { [weak self, queries] in
            let results = await queries.matches(requests)
            let landed = zip(asked, results).map { ($0.id, $0.key, Landed($1)) }
            // What Topology takes of them worked out off the main actor too, so landing takes in what
            // came and went, however many shapes a query found: set going with the state held for that
            // call alone (no state, no batch; nil for nothing to hand over, or for an editor gone, which
            // the landing asks again), and waited for holding none.
            guard !Task.isCancelled, let working = self.map({ $0.isEditorGone ? nil : $0.prepare(providing: landed, revision: revision) }) else { return }
            let prepared = await Self.prepared(by: working)
            guard !Task.isCancelled, let self, !isEditorGone else { return }
            batch = nil
            land(landed, revision: revision, prepared: prepared)
            #if DEBUG
            batchesLanded += 1
            #endif
        }
        #if DEBUG
        batchesAsked += 1
        #endif
    }

    /// Whether a match may be stood for: a public shape (Publishing's, worked out once); none without it.
    var admission: @Sendable (AnyShapeRecord) -> Bool {
        if let publishing = editor.publishing { return publishing.admitting }
        return { _ in false }
    }

    /// What a reference's query is asked as: on the recorded view, its public matches, first-match ones
    /// for eight (what All would add, for the panel), all-match ones for every one, counting apart the
    /// matches that would be stood for once made public (Publishing's `admittable`).
    func request(_ query: String, all: Bool) -> QueryMatchRequest {
        QueryMatchRequest(query, edges: .recorded, limit: all ? QueryMatchRequest.every : ReferenceStyle.firstFetched,
                          admitting: admission, holdingBack: editor.publishing?.admittable)
    }

    /// What `land` would hand Topology of what a batch answered, read and changing nothing: an answer for
    /// each reference still asking the question it was asked, no older than the latest that landed for
    /// that question, standing for what `land` has it stand for (the same ids, not copies).
    private func providing(_ results: [(id: ShapeID, key: ForwardingKey, landed: Landed)], revision: Int) -> [ShapeID: ProvidedForwarding] {
        var answers: [ShapeID: ProvidedForwarding] = [:]
        for (id, key, landed) in results {
            guard let finding = dynamic[id], finding.key == key else { continue }
            let found: QueryMatches
            switch landed {
            case .matches(let matches): found = matches
            case .refused: found = QueryMatches(canonical: "", ids: [], count: 0, revision: revision)
            case .failed, .askAgain: continue
            }
            if let applied = finding.applied[key], found.revision < applied { continue }
            answers[id] = ProvidedForwarding(key: key, shapes: stoodFor(found, all: finding.all), revision: found.revision)
        }
        return answers
    }

    /// What `land` would hand Topology of what a batch answered (`providing`), set to be worked out off
    /// the main actor as Topology would take it, against the index as it is as this asks
    /// (`TopologyIndex.preparer()`): what each will stand for and what came and went, for `land` to hand
    /// over with them. Nil without Topology or with nothing to hand over. The batch waits for it with
    /// `prepared(by:)`, holding nothing of the state.
    private func prepare(providing results: [(id: ShapeID, key: ForwardingKey, landed: Landed)], revision: Int) -> Task<PreparedForwarding, Never>? {
        let answers = providing(results, revision: revision)
        guard !answers.isEmpty, let preparer = editor.topology?.preparer() else { return nil }
        #if DEBUG
        let gate = preparingGate
        #endif
        return Task.detached(priority: Task.currentPriority) {
            #if DEBUG
            await gate?()
            #endif
            return preparer.prepare(answers)
        }
    }

    /// What `prepare` set to be worked out, once it is; nil for nothing. Static, so a batch waits for it
    /// holding nothing of the state. A batch let go of (`ask()` cancels it, and so does the state going)
    /// stops its preparing too.
    private static func prepared(by working: Task<PreparedForwarding, Never>?) async -> PreparedForwarding? {
        guard let working else { return nil }
        return await withTaskCancellationHandler { await working.value } onCancel: { working.cancel() }
    }

    /// No batch is out any more: waiters on Topology look again, as nothing may be provided to say so.
    private func settled() {
        slowTimer?.cancel()
        slowTimer = nil
        isSlow = false
        editor.topology?.settleSourceChanged()
    }

    // MARK: Landing

    /// Takes what a batch answered (or refused before asking, at `revision`): for each reference
    /// still asking the question it was asked (another key's answer is dropped), an answer no older
    /// than the latest that landed for that question (an older one is dropped), handed to Topology
    /// in one provide, kept as one of the last four answers of the reference, and told to the pill,
    /// the panel and the row. A refusal (a title or an id no shape has, a container that can't hold
    /// shapes, a query that can't be read or reads what the person is doing) is no matches, saying
    /// why; the deadline passing is a failure that can be retried; a query cancelled is asked again.
    /// `prepared` is what Topology was worked out to take of them off the main actor (`prepare`).
    private func land(_ results: [(id: ShapeID, key: ForwardingKey, landed: Landed)], revision: Int, prepared: PreparedForwarding? = nil) {
        var answers: [ShapeID: ProvidedForwarding] = [:], changed: Set<ShapeID> = []
        for (id, key, landed) in results {
            guard var finding = dynamic[id], finding.key == key else { continue }
            if finding.asked == key { finding.asked = nil }
            let status: ReferenceStatus, found: QueryMatches
            switch landed {
            case .matches(let matches):
                (status, found) = (.answered(matches), matches)
            case .refused(let message):
                (status, found) = (.refused(message), QueryMatches(canonical: "", ids: [], count: 0, revision: revision))
            case .failed(let failure):
                finding.outcome = .failed(failure)
                // A failed pill is neutral, as every pill that stands for nothing is, zoomed out as in full.
                finding.colors = nil
                finding.colorSources = []
                dynamic[id] = finding
                changed.insert(id)
                continue
            case .askAgain:
                finding.dirty = true
                dynamic[id] = finding
                continue
            }
            if let applied = finding.applied[key], found.revision < applied {
                dynamic[id] = finding
                continue
            }
            finding.applied[key] = found.revision
            let before = finding.outcome, colorsBefore = finding.colors
            finding.outcome = status
            // Every commit lands every reference again: its colors are read again only for an answer that is new, or when a
            // commit changed a match (`colorsStale`).
            if case .answered(let matches) = status {
                if !Self.says(status, theSameAs: before) || finding.colorsStale { takeColors(&finding, from: matches) }
            } else {
                finding.colors = nil
                finding.colorSources = []
            }
            dynamic[id] = finding
            if case .answered(let matches) = status { remember(RememberedAnswer(key: key, matches: matches), for: id) }
            answers[id] = ProvidedForwarding(key: key, shapes: stoodFor(found, all: finding.all), revision: found.revision)
            // Every commit asks every reference again: only an answer that says something new is told.
            if !Self.says(status, theSameAs: before) || finding.colors !== colorsBefore { changed.insert(id) }
        }
        if batch == nil {
            isSlow = false
            slowTimer?.cancel()
            slowTimer = nil
        }
        deliver(answers, changed: changed, prepared: prepared)
        if batch == nil { editor.topology?.settleSourceChanged() }
    }

    #if DEBUG
    /// Lands `matches` for the reference as a batch's answer to `key` would land (debug builds): for
    /// tests of what landing drops, which a batch alone can't be made to show.
    public func land(_ matches: QueryMatches, for id: ShapeID, key: ForwardingKey) {
        land([(id, key, .matches(matches))], revision: matches.revision)
    }
    #endif

    /// The file's colors, or what gives a shape one, changed: what each answer is drawn in is worked out again.
    func refreshAnswerColors() {
        for (id, finding) in dynamic {
            guard case .answered(let matches)? = finding.outcome else { continue }
            var finding = finding
            takeColors(&finding, from: matches)
            dynamic[id] = finding
        }
    }

    /// Works out the color an answer is drawn in and the matches it is read from.
    private func takeColors(_ finding: inout Finding, from matches: QueryMatches) {
        finding.colors = answerColors(matches, all: finding.all)
        finding.colorsStale = false
        let count = finding.all ? matches.ids.count : min(1, matches.ids.count)
        finding.colorSources = matches.count <= ReferenceStyle.sharedColorMost || !finding.all ? Set(matches.ids.prefix(count)) : []
    }

    /// A commit changed shapes: an answer drawn in a color read from a match it changed (or removed) may be drawn in another now.
    func noteColorSources(_ changes: ChangeSet) {
        for (id, finding) in dynamic where !finding.colorSources.isEmpty && !finding.colorsStale {
            let source = finding.colorSources
            if !changes.changed.isDisjoint(with: source) || !changes.removed.isDisjoint(with: source) || !changes.elsewhere.isDisjoint(with: source) {
                dynamic[id]?.colorsStale = true
            }
        }
    }

    /// Whether two answers to one question say the same: the same matches, count and matches held back
    /// (the revision they were taken at is no part of what a pill, a panel or a row shows).
    private static func says(_ status: ReferenceStatus, theSameAs other: ReferenceStatus?) -> Bool {
        guard let other else { return false }
        if case .answered(let now) = status, case .answered(let then) = other {
            return now.ids == then.ids && now.count == then.count && now.heldBack == then.heldBack
        }
        return status == other
    }

    /// What a reference stands for of what it found: the first match, or every one (the ids as found,
    /// not copied).
    private func stoodFor(_ matches: QueryMatches, all: Bool) -> [ShapeID] {
        all ? matches.ids : Array(matches.ids.prefix(1))
    }

    /// Hands answers to Topology, and tells the pills (drawn again), the panels (observed) and the
    /// table of contents' rows of `changed`.
    private func deliver(_ answers: [ShapeID: ProvidedForwarding], changed: Set<ShapeID>, prepared: PreparedForwarding? = nil) {
        if !answers.isEmpty { editor.topology?.provide(answers, prepared: prepared) }
        guard !changed.isEmpty else { return }
        for id in changed { answered.bump(id) }
        editor.setNeedsDisplay()
        editor.contentsDidChange(for: changed)
        // A first match's mirror follows the answer.
        layOutMirrors(among: changed)
    }

    // MARK: Kept answers

    private func remembered(_ key: ForwardingKey, for id: ShapeID) -> RememberedAnswer? {
        guard let answer = memo[id]?.answers.last(where: { $0.key == key }) else { return nil }
        memoClock += 1
        memo[id]?.used = memoClock
        return answer
    }

    /// Keeps `answer` as one of the last `ReferenceStyle.answersKept` of the reference, which is
    /// kept past its deletion (for its undo) but only among the `ReferenceStyle.memosKept` most
    /// recently landed or used, and while all the answers kept name at most
    /// `ReferenceStyle.memoIDsKept` shapes: a reference made past either lets go of the least recent
    /// one's, so the memo grows neither with every dynamic reference a session has made nor with how
    /// many shapes their queries find. A frame and a commit cost nothing of it; the scan is only when
    /// a bound is passed.
    private func remember(_ answer: RememberedAnswer, for id: ShapeID) {
        memoClock += 1
        let isNew = memo[id] == nil
        var kept = memo[id] ?? Memo()
        memoIDs -= kept.ids
        kept.answers.removeAll { $0.key == answer.key }
        kept.answers.append(answer)
        if kept.answers.count > ReferenceStyle.answersKept { kept.answers.removeFirst(kept.answers.count - ReferenceStyle.answersKept) }
        kept.used = memoClock
        memo[id] = kept
        memoIDs += kept.ids
        if isNew, memo.count > ReferenceStyle.memosKept { forgetLeastRecent(sparing: id) }
        while memoIDs > memoIDBound, memo.count > 1 { forgetLeastRecent(sparing: id) }
    }

    /// Lets go of the answers of the reference landed or used least recently, but `id`'s.
    private func forgetLeastRecent(sparing id: ShapeID) {
        guard let oldest = memo.filter({ $0.key != id }).min(by: { $0.value.used < $1.value.used })?.key,
              let gone = memo.removeValue(forKey: oldest) else { return }
        memoIDs -= gone.ids
    }
}
