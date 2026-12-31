import Canvas
import Connections
import CoreGraphics
import Foundation
import FullPage
import LanguageModels
import Mentions
import Observation
import Selection
import Titles
import Topology

/// What keeps a card in a row from being sent.
enum PromptCardProblem: Hashable {
    case gone, noWords, noAnswer

    /// After the card's name.
    var said: String {
        switch self {
        case .gone: "gone"
        case .noWords: "no words"
        case .noAnswer: "no answer yet"
        }
    }
}

/// A card put in a row, as it's called now.
struct PromptHeldCard: Hashable {
    let id: ShapeID
    let name: String
    let symbol: String
    let problem: PromptCardProblem?
    /// How many notes it stands for, where it's notes, and the words of the one where there's one.
    var notes: Int?
    var words: String?
}

/// That something a prompt's rows say has changed: read by its panel, which no commit may tell.
@MainActor @Observable
final class PromptsTold {
    var count = 0
}

/// What the prompts of one editor show and are asked with: the models last listed, how the app is signed in, what each prompt was last read to
/// send, and the rows Run found empty.
@MainActor
final class PromptState: PromptSending {
    /// A prompt as it was last read from the file: kept until something it was read from changes.
    struct Front {
        let card: PromptCard
        let press: PromptPress
        /// What that would send.
        let request: PromptRequest
        let skills: [String]
        /// The cards in each of its rows for them.
        let held: [PromptRow: [PromptHeldCard]]
        let reads: Reads
        /// Unlike any other front's.
        fileprivate(set) var version = 0
    }

    /// What something of a prompt was read from, to be read again when that changes.
    struct Reads {
        /// The shapes, and those of them whose contents were read too.
        var shapes: Set<ShapeID> = []
        var containers: Set<ShapeID> = []
        /// What each reference stood for: a query's answer lands with no commit.
        var stood: [ShapeID: [ShapeID]] = [:]
        var hasTurns = false
    }

    /// What has changed since a prompt's turns were asked (`PromptSince`), and what of it that was worked out from.
    private struct Since {
        /// With its corner at zero: where the card is changes nothing of it.
        let card: PromptCard
        let since: PromptSince
        let reads: Reads
    }

    private unowned let editor: CanvasEditor
    private var sinces: [ShapeID: Since] = [:]
    /// What each turn that was sent says.
    private var sent: [PartID: (of: PromptTurn, text: MentionText, names: [String])] = [:]
    private(set) var catalog = ModelCatalog.shipped
    private(set) var method: SignInMethod?
    private var fronts: [ShapeID: Front] = [:]
    private var made = 0
    private let told = PromptsTold()
    /// The rows found empty as the button was pressed.
    private var needed: [ShapeID: Set<PromptRow>] = [:]
    /// The one being typed in, all of its words shown, and which turn's words those are; nil for what's being written.
    private(set) var typed: ShapeID?
    private(set) var typedTurn: PartID?
    /// The turn that's opened, showing as it'd be asked with its rows under it: typed in, and after that for as long as its card is the one that's
    /// selected, or a drag is under way that may end on it, and no reply is written meanwhile: `reply` is what there was of one.
    private var opened: (prompt: ShapeID, turn: PartID, reply: MentionText)?
    private var isWatchingOpened = false
    /// What was opened with no press on the card to say it: the window makes its view later.
    private var opening: (place: ThreadPlace, prompt: ShapeID)?
    /// The part of a card that words open now were opened to from the keys, and the one of those just left.
    private var cameFrom: (prompt: ShapeID, part: String)?
    private var justLeft: (prompt: ShapeID, part: String)?
    /// The row Tab left a card's words for, and the words: ⇧Tab from it goes back to them.
    var walkedOutOf: (prompt: ShapeID, row: String, place: ThreadPlace)?
    /// The row of an answer the keys opened one of several runs from: going back to them all, they're on it again.
    private var openedRun: (prompt: ShapeID, row: String)?
    /// The answer whose words are typed in on its card, the part of it that is, and how many turns were folded over it as that began; read there,
    /// where it can't be typed in.
    private var answering: (answer: AnswerPlace, editing: PageEditing, folded: Int)?
    weak var answerEditor: AnswerEditor?
    /// The `{{name}}` its caret is in or beside, whose row is lit.
    var typedBlank: String? { didSet { if typedBlank != oldValue { editor.setNeedsDisplay() } } }
    private var listing: Task<Void, Never>?
    /// It has asked once since the sign-in last changed: a card goes by that, and what's pressed asks again.
    private var isListed = false
    private var signInObserver: (any NSObjectProtocol)?
    /// The caption that says why something doesn't go in, or why nothing was sent: this one's to take back.
    private var telling: ScheduledTask?
    /// The cards being carried over a prompt that would take them, and where the pointer has them: drawn small there (`CarriedCards`).
    var carried: (cards: [ShapeID], over: ShapeID, at: CGPoint)?
    /// What they'd do to the words there, and where; nil where a row says it.
    var aim: NoteAimMark?
    var prompts = KindOnBoard(PromptCard.kind)
    /// What each prompt's skills' arrows start at, in the order they come in, for those asked of.
    private var arrivals: [ShapeID: [ShapeID]] = [:]
    /// The arrow being dragged out of a skill, or of a pill that stands for one.
    private var dragged: (arrow: ShapeID, skill: ShapeID)?
    /// The words' lines, and the pieces under them, as they were last laid out.
    private var words: [ShapeID: (of: PromptWords.Source, laid: PromptWords)] = [:]
    private var pieces: [ShapeID: (of: PromptFront.Source, laid: [(CGPoint, CardPiece)])] = [:]
    private var turns: [ShapeID: [PartID: LaidTurn]] = [:]
    private var backs: [ShapeID: (version: Int, isBusy: Bool, notice: CardNotice?, opened: Set<Int>, width: CGFloat, side: SentSide)] = [:]

    init(editor: CanvasEditor) {
        self.editor = editor
        editor.promptParts?.prompt = self
        // Which of several runs is read says what its button asks.
        editor.promptBoard?.whenSaid { [weak self] prompt, said in
            guard said == .look || said == .standing else { return }
            if said == .look { self?.fronts[prompt] = nil }
            self?.told.count += 1
        }
        signInObserver = NotificationCenter.default.addObserver(forName: .languageModelSignInDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.signInDidChange() }
        }
    }

    isolated deinit {
        if let signInObserver { NotificationCenter.default.removeObserver(signInObserver) }
        listing?.cancel()
    }

    // MARK: The models

    /// Asks who's signed in and what may be asked, and lays the prompts out again if that changed. A picture, drawn once, asks nothing.
    func list() {
        guard listing == nil, !editor.answersAtOnce, let model = editor.languageModel else { return }
        isListed = true
        listing = Task { [weak self] in
            let method = await model.signInMethod()
            let catalog = await model.catalog()
            guard !Task.isCancelled, let self else { return }
            listing = nil
            guard method != self.method || catalog != self.catalog else { return }
            self.method = method
            self.catalog = catalog
            fronts = [:]
            told.count += 1
            let file = editor.file
            editor.shapesDidChangeLayout(Set(file.everyBoard.flatMap { file[$0].shapes }.filter { $0.kind == PromptCard.kind }.map(\.id)))
        }
    }

    private func signInDidChange() {
        listing?.cancel()
        listing = nil
        (method, isListed) = (nil, false)
        if !fronts.isEmpty { list() }
    }

    // MARK: Reading one

    /// What its button asks: the turn that's typed in, then what's been written, then a turn whose words were changed, then the last turn.
    func press(of prompt: ShapeID) -> PromptPress? { editor.promptBoard?.shownCard(of: prompt).map { press(of: prompt, $0) } }

    /// `card` has the side that's looked at as its turns.
    private func press(of prompt: ShapeID, _ card: PromptCard) -> PromptPress {
        guard !card.turns.isEmpty else { return PromptPress(.run) }
        let look = editor.promptBoard?.look(of: prompt) ?? ThreadLook(), thread = threadRuns(card, on: prompt)
        if let turn = asking(of: prompt, card), let index = card.turns.firstIndex(where: { $0.id == turn }) {
            return again(index, isNext: true, of: card, thread)
        }
        if !card.text.isBlank { return PromptPress(.reply, only: thread.picked) }
        let last = thread.visible.last ?? card.turns.count - 1
        let shown = thread.shown(at: last).compactMap { run -> AnswerOutcome? in if case .ended(let outcome) = run.phase { run.isWhole ? .finished : outcome } else { nil } }
        if shown.contains(.failed) {
            // Where some of its runs worked, they stay, and those that failed are asked again where they stand.
            let only = only(last, thread), runs = thread.runs[last]
            let failed = runs.indices.filter { runs[$0].isFailed && !runs[$0].isPassed && (only == nil || only == $0) }
            let isPartly = runs.contains { !$0.isFailed && !$0.isPassed }
            // While the rest run, the button waits for them all, but in the thread of one that's opened.
            return PromptPress(.retry, turn: card.turns[last].id, only: only, places: isPartly && (only != nil || !isRunning(prompt)) ? failed : [])
        }
        let since = since(prompt)
        // While Before shows, what's asked is the turn where the two part, which Now has asked since.
        if look.showsBefore, let before = card.before, card.turns.indices.contains(before.from) {
            return again(before.from, isNext: before.turns.last.map { since.old[$0.id] != nil } ?? false, of: card, thread)
        }
        func isOld(_ index: Int) -> Bool {
            guard let old = since.old[card.turns[index].id] else { return false }
            return only(index, thread).map(old.contains) ?? true
        }
        // Once the last answer is from before a change, the first that is: what came after it leans on an answer the old page gave.
        if isOld(last), let first = thread.visible.first(where: isOld) { return again(first, isNext: true, of: card, thread) }
        return again(last, isNext: shown.isEmpty || shown.contains { $0 == .stopped || $0 == .cutOff }, of: card, thread)
    }

    private func threadRuns(_ card: PromptCard, on prompt: ShapeID) -> ThreadRuns {
        ThreadRuns(card.turns.map { runs(of: $0.id, on: prompt) }, picked: editor.promptBoard?.look(of: prompt).picked)
    }

    /// The one run of a turn an opened thread is, to be asked alone; nil for all of them.
    private func only(_ index: Int, _ thread: ThreadRuns) -> Int? { thread.picked != nil && thread.runs[index].count > 1 ? thread.reads[index] : nil }

    /// A turn asked anew: the one way every ask of a turn is made, by the button, its menu and the keys.
    private func again(_ index: Int, isNext: Bool, of card: PromptCard, _ thread: ThreadRuns) -> PromptPress {
        PromptPress(.again(isNext: isNext), turn: card.turns[index].id, only: only(index, thread))
    }

    /// Asking a turn anew from that turn, and what it would send; nil where the side that's looked at has no such turn.
    func asking(_ prompt: ShapeID, from turn: PartID) -> (press: PromptPress, request: PromptRequest)? {
        if method == nil { list() }
        guard let card = editor.promptBoard?.shownCard(of: prompt), let index = card.turns.firstIndex(where: { $0.id == turn }) else { return nil }
        let press = again(index, isNext: true, of: card, threadRuns(card, on: prompt))
        return request(for: press, of: prompt, card).map { (press, $0) }
    }

    /// What a press would send: of a turn's runs, only those it's for.
    private func request(for press: PromptPress, of prompt: ShapeID, _ card: PromptCard) -> PromptRequest? {
        guard let request = editor.promptRequest(of: prompt, at: press.turn, catalog: catalog, method: method) else { return nil }
        if let turn = press.turn, !press.places.isEmpty {
            let runs = runs(of: turn, on: prompt), kept = editor.file[PromptAnswersProperty.self]
            let answers = kept[turn]
            return request.retrying(press.places.filter(runs.indices.contains).map { place in
                (runs[place], answers.indices.contains(place) ? kept.text(answers[place].message) : nil)
            })
        }
        guard let only = press.only else { return request }
        if let turn = press.turn { return request.only(runs(of: turn, on: prompt)[only]) }
        return card.turns.last.map { request.goingOn(from: only, on: runs(of: $0.id, on: prompt)[only].model) } ?? request
    }

    /// The turn a Run Again would start from, where that's an earlier one and the pointer or the keys are on its button.
    func lit(on prompt: ShapeID) -> PartID? {
        let isOn = editor.hoveredSpot == ShapeSpot(RunSpot(), on: prompt) || editor.selectedShapeIDs.contains(prompt) && editor.focusedPart?.id as? String == "run"
        guard isOn, !isBusy(prompt), let card = editor.promptBoard?.shownCard(of: prompt), case let press = press(of: prompt, card), case .again = press.kind,
              let turn = press.turn, turn != card.turns.last?.id else { return nil }
        return turn
    }

    /// What was said next last time: the turn Before has where the next reply goes.
    func saidNext(on prompt: ShapeID) -> PromptTurn? {
        guard let card = editor.promptBoard?.shownCard(of: prompt), let before = card.before else { return nil }
        let next = card.turns.count - before.parting(among: card.turns.count)
        return before.turns.indices.contains(next) ? before.turns[next] : nil
    }

    // MARK: What has changed since

    /// What has changed since a prompt's turns were asked, kept until something it was worked out from changes.
    func since(_ prompt: ShapeID) -> PromptSince {
        guard var card = editor.promptBoard?.shownCard(of: prompt), !card.turns.isEmpty else { return PromptSince() }
        card = Self.asked(card)
        if let kept = sinces[prompt], kept.card == card, editor.standsAsRead(kept.reads.stood) { return kept.since }
        let isBefore = editor.promptBoard?.look(of: prompt).showsBefore == true
        let since = Since(card: card, since: editor.promptSince(prompt, of: card, isBefore: isBefore), reads: reads(of: card, on: prompt, asking: []))
        sinces[prompt] = since
        return since.since
    }

    /// A card with what says nothing of what has changed left out: where it is, and what's being written and not asked.
    private static func asked(_ card: PromptCard) -> PromptCard {
        var card = card
        (card.frame, card.text, card.blanks, card.edits) = (.zero, "", [], [])
        return card
    }

    /// The turn the button asks anew, if it asks one: the one typed in, or, with one opened or nothing written in the box, the first that's opened
    /// or whose words were changed.
    func asking(of prompt: ShapeID, _ card: PromptCard) -> PartID? {
        if typed == prompt, let turn = typedTurn, card.turns.contains(where: { $0.id == turn }) { return turn }
        let opened = opened(of: prompt, card)
        return card.text.isBlank || opened != nil ? card.turns.first { $0.id == opened || card.edit(of: $0.id) != nil }?.id : nil
    }

    private func opened(of prompt: ShapeID, _ card: PromptCard) -> PartID? {
        opened.flatMap { $0.prompt == prompt && $0.reply == card.text ? $0.turn : nil }.flatMap { turn in card.turns.contains { $0.id == turn } ? turn : nil }
    }

    /// The turns that show as they'd be asked: opened, or with words changed and not asked yet.
    func anew(of prompt: ShapeID, _ card: PromptCard) -> [PartID] {
        let asking = asking(of: prompt, card), opened = opened(of: prompt, card)
        return card.turns.map(\.id).filter { $0 == asking || $0 == opened || card.edit(of: $0) != nil }
    }

    /// A turn's runs as they are now: those under way, or what's kept of them.
    private func runs(of turn: PartID, on prompt: ShapeID) -> [PromptRun] { editor.promptRuns(of: turn, on: prompt) }

    func isRunning(_ prompt: ShapeID) -> Bool { editor.promptBoard?.standing(of: prompt) == .running }

    /// Its button waits for what's running, but for one of several runs that's over, which may be asked again beside the rest.
    func isBusy(_ prompt: ShapeID) -> Bool {
        guard isRunning(prompt) else { return false }
        // What runs on another turn than the button's, as on the other side of the talk, is waited for whole.
        guard let press = press(of: prompt), let only = press.only, let live = editor.promptBoard?.runs(of: prompt), live.turn == press.turn else { return true }
        return !live.runs[only].isOver
    }

    /// Its button is Stop: it waits for what has no Stop of its own on the card as it shows.
    func buttonStops(_ prompt: ShapeID) -> Bool { isBusy(prompt) && PromptMetrics.shown(of: prompt, in: editor)?.showsStop != true }

    /// What it would send as the file is this moment, never what was kept: a press goes by this.
    func request(of prompt: ShapeID, at turn: PartID?) -> PromptRequest? {
        if method == nil { list() }
        return editor.promptRequest(of: prompt, at: turn, catalog: catalog, method: method)
    }

    /// What its button would send as the file is this moment.
    func pressed(_ prompt: ShapeID) -> Front? {
        if method == nil { list() }
        guard let front = read(prompt) else { return nil }
        if front.request != fronts[prompt]?.request {
            keep(front, of: prompt)
            editor.setNeedsDisplay()
        }
        return front
    }

    /// Read by a view that goes by what the prompts say, to be drawn again.
    func follow() { _ = told.count }

    /// The same as it was last read, for its card.
    func front(of prompt: ShapeID) -> Front? {
        if let kept = fronts[prompt], editor.standsAsRead(kept.reads.stood) { return kept }
        if !isListed { list() }
        guard let front = read(prompt) else { return nil }
        return keep(front, of: prompt)
    }

    @discardableResult
    private func keep(_ front: Front, of prompt: ShapeID) -> Front {
        made += 1
        var front = front
        front.version = made
        fronts[prompt] = front
        return front
    }

    private func read(_ prompt: ShapeID) -> Front? {
        guard let card = editor.promptBoard?.shownCard(of: prompt) else { return nil }
        let press = press(of: prompt, card)
        guard let request = request(for: press, of: prompt, card) else { return nil }
        let anew = anew(of: prompt, card)
        var held: [PromptRow: [PromptHeldCard]] = [:]
        for turn in [nil] + anew {
            guard let asked = card.asked(at: turn) else { continue }
            for name in asked.names { held[.blank(name, of: turn)] = asked.values(of: name).map(self.held) }
        }
        return Front(card: card, press: press, request: request, skills: editor.joinedSkills(of: prompt).map { editor.skillName($0.skill) }, held: held,
                     reads: reads(of: card, on: prompt, asking: anew))
    }

    /// The shapes a prompt's card goes by: what's in its words and its blanks, in those of its turns, and its skill.
    private func reads(of card: PromptCard, on prompt: ShapeID, asking: [PartID]) -> Reads {
        let file = editor.file, registry = editor.registry
        var reads = Reads(shapes: [prompt], hasTurns: !card.turns.isEmpty)
        func follow(_ card: ShapeID) {
            guard reads.shapes.insert(card).inserted, let record = file.record(card) else { return }
            // Those a note names, which it says by their names.
            reads.shapes.formUnion(registry.words(of: record)?.mentioned ?? [])
            if let standing = editor.standing(of: card) {
                reads.stood[card] = standing.stood
                standing.stood.forEach(follow)
                if let named = standing.named { follow(named) }
            }
            guard registry.isContainer(record), let board = file.board(containing: card) else { return }
            reads.containers.insert(card)
            file[board].contents(of: card, containingKinds: registry.containingKinds).forEach(follow)
        }
        for turn in [nil] + asking {
            guard let asked = card.asked(at: turn) else { continue }
            asked.text.mentioned.forEach(follow)
            asked.askedBlanks.flatMap(\.values).map(\.card).forEach(follow)
        }
        // Those of the turns before are read too, for what's in their words where a run goes by them, and for what they're called.
        for turn in card.everyTurn { (turn.text.mentioned + turn.blanks.flatMap(\.values).map(\.card)).forEach(follow) }
        // And the pills the skills are reached through, which stand where their order goes by.
        for one in editor.joinedSkills(of: prompt) { follow(one.skill); follow(one.end) }
        return reads
    }

    /// What a turn that was sent says, and what each pill of it says: worked out once, as nothing on the board changes it.
    func sent(_ turn: PromptTurn) -> (text: MentionText, names: [String]?) {
        if let kept = sent[turn.id], kept.of == turn { return (kept.text, kept.names) }
        let text = turn.said, names = text.labels
        sent[turn.id] = (turn, text, names)
        return (text, names)
    }

    /// Words asked, as a turn shows them.
    func said(_ asking: some PromptAsking, filled: [String: PromptValue] = [:]) -> MentionText { editor.said(asking, filled: filled) }

    func held(_ value: PromptValue) -> PromptHeldCard {
        let notes = editor.rowNotes(value.card), words = editor.noted(value.card).map(NamedNote.run)
        let problem: PromptCardProblem? = switch editor.sentWords(of: value) {
        // A note with a title and nothing under it has no words to say.
        case .success: notes?.count == 1 && words == nil ? .noWords : nil
        case .failure(.gone): .gone
        case .failure(.notText): .noWords
        case .failure(.noAnswer): .noAnswer
        }
        // A reference for one shape has its symbol.
        var original = value.card
        if let standing = editor.standing(of: value.card), editor.topology?.directPart(of: value.card) == nil,
           let one = standing.named ?? (standing.stood.count == 1 ? standing.stood[0] : nil) {
            original = one
        }
        return PromptHeldCard(id: value.card, name: editor.promptName(of: value),
                              symbol: editor.mentions?.resolve(original).appearance?.systemImage ?? PromptFront.cardSymbol, problem: problem, notes: notes?.count, words: words)
    }

    // MARK: Laid out

    func words(_ source: PromptWords.Source, of prompt: ShapeID) -> PromptWords {
        if let kept = words[prompt], kept.of == source { return kept.laid }
        let laid = PromptWords(source)
        words[prompt] = (source, laid)
        return laid
    }

    /// A turn as it was last laid out, where nothing of it is different.
    func turn(_ source: LaidTurn.Source, of prompt: ShapeID, make: () -> LaidTurn) -> LaidTurn {
        if let kept = turns[prompt]?[source.turn], kept.source == source { return kept }
        let laid = make()
        turns[prompt, default: [:]][source.turn] = laid
        return laid
    }

    func back(of prompt: ShapeID, width: CGFloat, opened: Set<Int>) -> SentSide? {
        guard let front = front(of: prompt) else { return nil }
        let isBusy = isBusy(prompt), notice = editor.promptBoard?.notice(of: prompt)
        if let kept = backs[prompt], (kept.version, kept.isBusy, kept.width) == (front.version, isBusy, width), kept.opened == opened, kept.notice == notice { return kept.side }
        let side = SentSide(of: prompt, front, method: method, notice: notice, isBusy: isBusy, opened: opened, width: width)
        backs[prompt] = (front.version, isBusy, notice, opened, width, side)
        return side
    }

    /// The row what's carried would go in, which the canvas rings and tints (`editor.hintedPart`): the card draws neither again.
    func landing(on prompt: ShapeID, among rows: [PromptRow]) -> PromptRow? {
        guard carried != nil, editor.hintedShapeID == prompt, let part = editor.hintedPart else { return nil }
        return rows.first { $0.id == part }
    }

    /// The row whose list is open, on its card.
    func listed(on prompt: ShapeID) -> PromptRow? { editor.promptPicks?.open.flatMap { $0.prompt == prompt ? $0.row : nil } }

    func pieces(_ source: PromptFront.Source, of prompt: ShapeID, make: () -> [(CGPoint, CardPiece)]) -> [(CGPoint, CardPiece)] {
        if let kept = pieces[prompt], kept.of == source { return kept.laid }
        let laid = make()
        pieces[prompt] = (source, laid)
        return laid
    }

    // MARK: Opened in place

    /// Opens the words being written, a turn's to be asked anew, or an answer's to be selected, as a press on them does.
    func open(_ place: ThreadPlace, of prompt: ShapeID) {
        // Asked for with the keys on a part of a card: they're back on these words' part as they're left.
        let byKeys = editor.focusedPart != nil
        editor.endEditing()
        opening = (place, prompt)
        cameFrom = byKeys ? (prompt, place.press) : nil
        editor.beginEditing(prompt)
        if editor.editingShapeID != prompt { opening = nil }
    }

    /// What's opened as a card is pressed there, or with no press: what was asked for, else the words being written.
    func placeToOpen(_ prompt: ShapeRecord<PromptCard>, at point: CGPoint?) -> ThreadPlace {
        if let opening, opening.prompt == prompt.id { return opening.place }
        guard let point else { return .box }
        let context = editor.shapeContext, corner = context.frame(of: prompt).origin
        return PromptMetrics(prompt, in: context).place(at: CGPoint(x: point.x - corner.x, y: point.y - corner.y)) ?? .box
    }

    /// The words typed in on a card; nil while none are.
    func typing(in prompt: ShapeID) -> ThreadPlace? { typed == prompt ? typedTurn.map { .you($0) } ?? .box : nil }

    func type(in prompt: ShapeID, at turn: PartID?) {
        guard typed != prompt || typedTurn != turn else { return }
        (typed, typedTurn) = (prompt, turn)
        if opened?.prompt != prompt || turn == nil { close() }
        opened = turn.map { (prompt, $0, editor.shape(inFile: prompt)?.typed(as: PromptCard.self)?.props.text ?? "") }
        watchOpened()
        typingDidChange(prompt)
        // A turn that's opened shows its rows.
        let room = editor.service(PromptRoom.self)
        if turn != nil { room?.typing(in: prompt) }
        room?.make(for: prompt, as: ThreadStyle.edit)
    }

    /// Folds the turn that's opened back to what was sent, but for words that were changed.
    func close() {
        guard let was = opened else { return }
        opened = nil
        guard editor.shape(inFile: was.prompt) != nil else { return }
        editor.service(PromptRoom.self)?.leave(was.prompt)
        typingDidChange(was.prompt)
    }

    /// Its card isn't the one that's selected any more, and nothing held may yet be let go on it.
    private func watchOpened() {
        guard opened != nil, !isWatchingOpened else { return }
        isWatchingOpened = true
        withObservationTracking {
            _ = (editor.selectedShapeIDs, editor.session == nil)
        } onChange: { [weak self] in
            MainActor.assumeIsolated {
                _ = self?.editor.scheduler.schedule(after: .zero) { [weak self] in
                    guard let self else { return }
                    isWatchingOpened = false
                    if let opened, editor.session == nil, typed != opened.prompt, editor.selectedShapeIDs != [opened.prompt] { close() }
                    watchOpened()
                }
            }
        }
    }

    /// Which part of an answer is typed in, and how many lines it has, for its card to be laid out with; none once it's over.
    func type(in answer: AnswerPlace, _ editing: PageEditing) {
        guard answering?.answer != answer || answering?.editing != editing else { return }
        answering = (answer, editing, folded(on: answer.prompt) ?? PromptMetrics.shown(of: answer.prompt, in: editor)?.thread.folded ?? 0)
        editor.shapesDidChangeLayout([answer.prompt])
    }

    /// How many turns stay folded while an answer is typed in, so that the words don't move as it grows; nil while none is.
    func folded(on prompt: ShapeID) -> Int? { answering.flatMap { $0.answer.prompt == prompt ? $0.folded : nil } }

    /// What's typed in of a turn's answers.
    func answering(_ turn: PartID, on prompt: ShapeID) -> (run: Int, editing: PageEditing)? {
        answering.flatMap { $0.answer.prompt == prompt && $0.answer.turn == turn ? ($0.answer.run, $0.editing) : nil }
    }

    /// The answer's words are left: how many turns are folded follows from it as it is now, and what the typing pushed goes back as far as that
    /// makes its card shorter.
    func stopAnswering(on prompt: ShapeID) {
        if opened?.prompt != prompt { editor.service(PromptRoom.self)?.leave(prompt) }
        guard answering?.answer.prompt == prompt else { return }
        answering = nil
        editor.shapesDidChangeLayout([prompt])
    }

    /// A turn's words are no longer open on its page.
    func stopTyping(in prompt: ShapeID) {
        guard typed == prompt else { return }
        (typed, typedTurn, typedBlank) = (nil, nil, nil)
        typingDidChange(prompt)
    }

    /// What its button asks may be another turn.
    private func typingDidChange(_ prompt: ShapeID) {
        fronts[prompt] = nil
        told.count += 1
        editor.shapesDidChangeLayout([prompt])
    }

    /// An answer's words as the card has them now, how far down it, which of the turn's runs it is, and whether it's faint; nil with none to read.
    func answer(of turn: PartID, on prompt: ShapeID) -> (sheet: PageSheet, top: CGFloat, run: Int, isDim: Bool)? {
        guard let record = editor.document[prompt]?.typed(as: PromptCard.self) else { return nil }
        let metrics = PromptMetrics(record, in: editor.shapeContext)
        guard metrics.back == nil, let placed = metrics.thread[turn], let sheet = placed.turn.sheet else { return nil }
        return (sheet, placed.y + placed.turn.top, placed.turn.place ?? 0, placed.isAskedAnew || placed.isAfter)
    }

    /// Reads one of several runs of a turn; a later turn's that went on from it is read with it.
    func read(_ index: Int, of turn: PartID, on prompt: ShapeID) {
        let picked = picked(for: index, of: turn, on: prompt), row = ThreadPlace.run(index, of: turn)
        let byKeys = editor.focusedPart?.id == AnyHashable(row)
        editor.promptBoard?.look(at: prompt) { $0.picked = picked }
        // Its row has gone: the keys go to the line that goes back.
        if byKeys {
            openedRun = (prompt, row)
            editor.focusPart(ThreadPlace.allRuns, of: prompt)
        }
    }

    /// Back from one of several runs to a row for each.
    func readAll(on prompt: ShapeID) {
        let byKeys = editor.focusedPart != nil
        editor.promptBoard?.look(at: prompt) { $0.picked = nil }
        if byKeys, let openedRun, openedRun.prompt == prompt { editor.focusPart(openedRun.row, of: prompt) }
    }

    /// Stops what a prompt has running; false where nothing is.
    func stop(_ prompt: ShapeID) -> Bool {
        guard isRunning(prompt) else { return false }
        editor.promptParts?.runs?.stop(prompt, at: nil)
        return true
    }

    /// Shows a side of the talk. A thread that's opened stays open where the other side has it too: the same cards, on the same model.
    func show(before: Bool, of prompt: ShapeID) {
        func last() -> [PromptRun] { editor.promptBoard?.shownCard(of: prompt)?.turns.last.map { runs(of: $0.id, on: prompt) } ?? [] }
        let shown = last(), opened = editor.promptBoard?.look(of: prompt).picked.flatMap { shown.indices.contains($0) ? shown[$0] : nil }
        editor.promptBoard?.look(at: prompt) { $0.showsBefore = before; $0.picked = nil }
        guard let opened, let same = last().firstIndex(where: { $0.model == opened.model && $0.filled.mapValues(\.card) == opened.filled.mapValues(\.card) }) else { return }
        editor.promptBoard?.look(at: prompt) { $0.picked = same }
    }

    /// Which of the last turn's runs went on from one of a turn's; nil for none.
    func picked(for index: Int, of turn: PartID, on prompt: ShapeID) -> Int? {
        guard let card = editor.promptBoard?.shownCard(of: prompt), let place = card.turns.firstIndex(where: { $0.id == turn }) else { return nil }
        let live = editor.promptBoard?.runs(of: prompt), kept = editor.file[PromptAnswersProperty.self]
        let after = card.turns[(place + 1)...].map { turn in live.flatMap { $0.turn == turn.id ? $0.runs.map(\.from) : nil } ?? kept[turn.id].map(\.from) }
        guard let last = after.last else { return index }
        return last.indices.first { start in
            var at = start
            for froms in after.reversed() { at = froms.indices.contains(at) ? froms[at] : 0 }
            return at == index
        }
    }

    // MARK: What keeps it from being sent

    func needed(of prompt: ShapeID) -> Set<PromptRow> { needed[prompt] ?? [] }

    /// The rows found empty say so, and the keys go to the first thing in the way: into the words, where there are none. What's in the way in the
    /// words is said under the card.
    func show(_ obstacles: [PromptRequest.Obstacle], of prompt: ShapeID) {
        guard let card = editor.promptBoard?.shownCard(of: prompt) else { return }
        let turn = press(of: prompt, card).turn
        let rows = obstacles.compactMap { if case .needed(let name) = $0 { PromptRow.blank(name, of: turn) } else { nil } }
        if !rows.isEmpty {
            needed[prompt] = Set(rows)
            editor.shapesDidChangeLayout([prompt])
        }
        let words = obstacles.lazy.compactMap { self.said($0, of: prompt, at: turn) }.first
        if let words { tell(words, at: .under(prompt), for: .seconds(4)) }
        // Its full page says what's in the way itself, and the card under it takes no keys.
        guard editor.page != prompt else { return }
        if obstacles.contains(.noWords) { open(turn.map { .you($0) } ?? .box, of: prompt) }
        else if let part = obstacles.lazy.compactMap({ self.part($0, of: prompt, at: turn) }).first {
            // The rows are the front's.
            editor.promptBoard?.look(at: prompt) { $0.isTurned = false }
            // A turn asked again has its rows only once its words are open.
            if let turn, PromptMetrics.shown(of: prompt, in: editor)?.rows.contains(where: { $0.row.press == part }) == false { open(.you(turn), of: prompt) }
            else { editor.focusPart(part, of: prompt) }
        }
    }

    private func row(of card: ShapeID, in prompt: ShapeID, at turn: PartID?) -> PromptRow? {
        guard let asked = editor.shape(inFile: prompt)?.typed(as: PromptCard.self)?.props.asked(at: turn) else { return nil }
        return asked.names.first { name in asked.values(of: name).contains { $0.card == card } }.map { .blank($0, of: turn) }
    }

    private func part(_ obstacle: PromptRequest.Obstacle, of prompt: ShapeID, at turn: PartID?) -> String? {
        switch obstacle {
        case .needed(let name), .gone(.some(let name), _), .notText(.some(let name), _): PromptRow.blank(name, of: turn).press
        case .noAnswer(let card): row(of: card, in: prompt, at: turn)?.press
        case .retired: PromptRow.model.press
        case .tooLong, .tooMany: PromptFront.sentPress
        case .noWords, .gone(nil, _), .notText(nil, _): nil
        }
    }

    /// Of a card in the words: a row says its own.
    private func said(_ obstacle: PromptRequest.Obstacle, of prompt: ShapeID, at turn: PartID?) -> String? {
        switch obstacle {
        case .gone(nil, let label): "\(label) · \(PromptCardProblem.gone.said)"
        case .notText(nil, let label): "\(label) · \(PromptCardProblem.noWords.said)"
        case .noAnswer(let card) where row(of: card, in: prompt, at: turn) == nil:
            "\(held(PromptValue(card: card, label: PromptCardStyle.label)).name) · \(PromptCardProblem.noAnswer.said)"
        default: nil
        }
    }

    /// Says something over the board for a while, and for as long as a drag is under way.
    func tell(_ words: String, at place: CardNotes.Place, for time: Duration) {
        telling?.cancel()
        editor.cardNotes?.say(words, at: place)
        takeBack(after: time)
    }

    private func takeBack(after time: Duration) {
        telling = editor.scheduler.schedule(after: time) { [weak self] in
            guard let self else { return }
            if editor.session == nil { takeBack() } else { takeBack(after: time) }
        }
    }

    /// What another part says there is left alone.
    func takeBack() {
        guard let telling else { return }
        telling.cancel()
        self.telling = nil
        editor.cardNotes?.say(nil, at: .pointer(.zero))
    }

    // MARK: Changes

    /// What it says of one prompt is worked out again at the next asking.
    func readAnew(_ prompt: ShapeID) { forget { id, _ in id == prompt } }

    private func forget(_ isOld: (ShapeID, Reads) -> Bool) {
        // A card is taller by the lines that say what changed, so those are worked out again now, and the card laid out where they aren't as they were.
        for (id, was) in sinces.filter({ isOld($0.key, $0.value.reads) }) {
            // A letter typed in the box of a long talk is a write to its card that nothing it says goes by.
            var others = was.reads
            others.shapes.remove(id)
            if !isOld(id, others), editor.promptBoard?.shownCard(of: id).map(Self.asked) == was.card { continue }
            sinces[id] = nil
            if editor.shape(inFile: id) != nil, since(id) != was.since { editor.shapesDidChangeLayout([id]) }
        }
        let old = fronts.filter { isOld($0.key, $0.value.reads) }.map(\.key)
        for id in old {
            fronts[id] = nil
            // What a turn's runs are called is by their cards' names.
            turns[id] = turns[id]?.filter { $0.value.source.runs.count == 1 }
            if editor.shape(inFile: id) == nil { (words[id], pieces[id], turns[id], backs[id]) = (nil, nil, nil, nil) }
        }
        // A row that's filled asks for nothing any more.
        for (id, rows) in needed {
            guard let card = editor.shape(inFile: id)?.typed(as: PromptCard.self)?.props else { continue }
            let empty = rows.filter { row in if case .blank(let name, let turn) = row { card.asked(at: turn)?.values(of: name).isEmpty == true } else { false } }
            if empty != rows { needed[id] = empty.isEmpty ? nil : empty }
        }
        guard !old.isEmpty else { return }
        // How tall a turned one is follows from what it would send.
        let turned = Set(old.filter { editor.promptBoard?.look(of: $0).isTurned == true })
        if !turned.isEmpty { editor.shapesDidChangeLayout(turned) }
        told.count += 1
        editor.setNeedsDisplay()
    }
}

extension PromptState: EditorService {
    /// A rehearsal lays a prompt out as the person's editor does: with an effort row or without.
    func rehearsalDidBegin(from source: CanvasEditor, in editor: CanvasEditor) {
        guard let state = source.service(PromptState.self) else { return }
        (catalog, method) = (state.catalog, state.method)
    }

    /// Escape, or ⇧Tab, out of words the keys opened: the keys are on their part again.
    func goBack(to prompt: ShapeID) {
        guard let justLeft, justLeft.prompt == prompt else { return }
        self.justLeft = nil
        editor.focusPart(justLeft.part, of: prompt)
    }

    func editingDidEnd(_ id: ShapeID, in editor: CanvasEditor) {
        (justLeft, cameFrom) = (cameFrom, nil)
        opening = nil
        stopTyping(in: id)
        stopAnswering(on: id)
    }

    func boardWasPressed(in editor: CanvasEditor) { takeBack() }

    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        prompts.follow(changes, in: editor)
        followDrag(changes)
        // Asked, or taken away.
        if let was = opened, changes.changed.contains(was.prompt) || changes.replacedDocument,
           editor.promptBoard?.shownCard(of: was.prompt)?.turns.contains(where: { $0.id == was.turn }) != true { close() }
    }

    /// What a prompt's skills' arrows start at, in order (`PromptCardDefinition.geometry`).
    func arrivals(of prompt: ShapeID) -> [ShapeID] {
        if let kept = arrivals[prompt] { return kept }
        let ends = editor.joinedSkills(of: prompt).map(\.end)
        arrivals[prompt] = ends
        return ends
    }

    /// What a prompt's skills are called, in order.
    func skillNames(of prompt: ShapeID) -> [String] { arrivals(of: prompt).compactMap { editor.skill(at: $0) }.map { editor.skillName($0) } }

    /// A card is laid out anew where an arrow of a skill came or went, or what they start at moved past another.
    private func followArrivals(_ changes: ChangeSet) {
        var asked: Set<ShapeID> = []
        for id in changes.added.union(changes.changed.subtracting(changes.moved)).union(changes.removed).union(changes.elsewhere) {
            for record in [editor.shape(inFile: id), changes.before(id)] {
                if let ends = record.flatMap(editor.registry.connectionEnds(of:)), editor.shape(inFile: ends.to)?.kind == PromptCard.kind { asked.insert(ends.to) }
            }
        }
        // Moved, or written where it stands.
        let touched = changes.moved.union(changes.changed)
        if !touched.isEmpty {
            for (prompt, ends) in arrivals where ends.count > 1 && !touched.isDisjoint(with: ends) { asked.insert(prompt) }
        }
        if changes.replacedDocument { asked.formUnion(arrivals.keys) }
        var changed: Set<ShapeID> = []
        for prompt in asked {
            let before = arrivals[prompt] ?? []
            arrivals[prompt] = nil
            if arrivals(of: prompt) != before { changed.insert(prompt) }
        }
        guard !changed.isEmpty else { return }
        forget { prompt, _ in changed.contains(prompt) }
        editor.shapesDidChangeLayout(changed)
    }

    /// An arrow just put down with one end, at a skill: what a drag from its dot begins with.
    private func followDrag(_ changes: ChangeSet) {
        guard !changes.added.isEmpty, let connector = editor.registry.connectorKind else { return }
        for id in changes.added {
            guard let record = editor.document[id], record.kind == connector else { continue }
            let bound = record.boundShapes(in: editor.shapeContext)
            guard bound.count == 1, let end = bound.first, let skill = editor.skill(at: end) else { continue }
            dragged = (id, skill)
        }
    }

    /// The name of the skill that would be joined if the drag under way were let go: by its dot, or carried.
    func joining(_ prompt: ShapeID) -> String? {
        guard editor.session != nil else { return nil }
        if let carried, carried.over == prompt, editor.hintedShapeID == prompt, let skill = carried.cards.lazy.compactMap({ self.editor.skill(at: $0) }).first {
            return editor.skillName(skill)
        }
        guard let dragged, editor.session?.touching.contains(dragged.arrow) == true, let record = editor.document[dragged.arrow],
              record.boundShapes(in: editor.shapeContext).contains(prompt) else { return nil }
        return editor.skillName(dragged.skill)
    }

    func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        // Once every service has taken the commit in: which arrows there are is Topology's.
        followArrivals(changes)
        if !changes.restoredStep, !changes.replacedDocument { startStrangers(among: changes) }
        guard !fronts.isEmpty || !needed.isEmpty || !sinces.isEmpty else { return }
        // Where a shape is says nothing of what's sent, but in a container, which is read down the board.
        let written = changes.added.union(changes.changed.subtracting(changes.moved)).union(changes.removed).union(changes.elsewhere)
        let places = Set(written.union(changes.moved).compactMap { editor.shape(inFile: $0)?.container })
        // An arrow may join a skill to any prompt, or part them; a pull's lines are in a page that has it.
        let isAny = changes.replacedDocument || changes.fileValues.contains(PulledLinesProperty.key) || written.contains { id in
            (editor.shape(inFile: id) ?? changes.before(id)).map { editor.registry.connectionEnds(of: $0) != nil } ?? false
        }
        let answered = changes.fileValues.contains(PromptAnswersProperty.key)
        forget { prompt, reads in
            isAny || !reads.shapes.isDisjoint(with: written) || !reads.containers.isDisjoint(with: places)
                || answered && (reads.hasTurns || reads.shapes.contains { $0 != prompt && editor.shape(inFile: $0)?.kind == PromptCard.kind })
        }
    }

    /// The answers of a prompt pasted from another file stayed there (`PromptCard.startOver`).
    private func startStrangers(among changes: ChangeSet) {
        let new = changes.added.union(changes.elsewhere).filter { id in
            changes.before(id) == nil && editor.shape(inFile: id)?.typed(as: PromptCard.self)?.props.everyTurn.isEmpty == false
        }
        guard !new.isEmpty else { return }
        let file = editor.file, kept = file[PromptAnswersProperty.self]
        // A copy of one of this file's says what the one it's of does, whatever came of it.
        let known = Set(file.everyBoard.flatMap { file[$0].shapes }.filter { !new.contains($0.id) }.flatMap { $0.typed(as: PromptCard.self)?.props.everyTurn.map(\.id) ?? [] })
        let strangers = new.filter { id in editor.shape(inFile: id)?.typed(as: PromptCard.self)?.props.everyTurn.allSatisfy { kept[$0.id].isEmpty && !known.contains($0.id) } == true }
        guard !strangers.isEmpty else { return }
        editor.undoHistory.finishing("prompts.strangers") { [weak editor] in
            guard let editor else { return }
            editor.transact(on: editor.undoHistory.openBoard ?? editor.board) { transaction in
                for id in strangers {
                    transaction.update(inFile: id) { $0.modify(as: PromptCard.self) { $0.props.startOver() } }
                }
            }
        }
    }

    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) { prompts.forget() }

    func boardDidSettle(_ change: BoardChange, in editor: CanvasEditor) {
        if change.isFileReplaced { forget { _, _ in true } }
    }

    func shapesDidChangeLayout(_ ids: Set<ShapeID>, in editor: CanvasEditor) {
        // What a card shows is worked out by others, a formula's value say, with no commit. Its own layout says nothing of what it sends, and changes
        // with every word that comes.
        forget { prompt, reads in reads.shapes.contains { $0 != prompt && ids.contains($0) } }
        // Its turns' pills may be what changed, which whoever names them is still taking in.
        if let answerEditor, ids.contains(answerEditor.shapeID) { editor.onceSettled { [weak answerEditor] in answerEditor?.follow() } }
    }
}

/// A prompt's Run Again, as the pointer is on it.
struct RunSpot: Hashable, Sendable {}
