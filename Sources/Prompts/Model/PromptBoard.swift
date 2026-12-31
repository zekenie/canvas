import Adornments
import Canvas
import Topology
import Foundation

// What one part of the kit tells another, which knows nothing of it: a page draws the lines its formulas come to (Pull works them out) and
// what its folder changed (Folder says), a skill says where it's saved, and a prompt how its runs are (Run says). A part says what it knows of a
// shape here; whoever draws the shape reads it. What a part asks another to do is `PromptParts`.

/// What a page's pull comes to now.
public enum PullAnswer: Hashable, Sendable {
    /// Not worked out yet: the last lines, if there are any.
    case waiting([PulledLine])
    case lines([PulledLine])
    /// It works and finds nothing, in the words the page says ("no liked commits").
    case nothing(String)
    /// The formula has a mistake: what it is, and the last lines that worked.
    case mistake(String, last: [PulledLine])

    /// What the page shows of it.
    public var lines: [PulledLine] {
        switch self {
        case .waiting(let lines), .lines(let lines), .mistake(_, let lines): lines
        case .nothing: []
        }
    }
}

/// The page being typed in, as its card is laid out meanwhile.
public struct PageEditing: Hashable, Sendable {
    /// A page of more lines than this folds to its headings.
    static let foldsPast = 60

    /// A long page's folding waits until the typing ends.
    public var isUnfolded: Bool
    /// The part whose text is typed in, the line of the source it starts on and how many it has: none where it's empty and has no line.
    public var chunk: PageChunk
    public var first: Int
    public var lines: Int

    public init(isUnfolded: Bool, chunk: PageChunk, first: Int, lines: Int) {
        self.isUnfolded = isUnfolded
        self.chunk = chunk
        self.first = first
        self.lines = lines
    }
}

/// What a listener of the board is told changed of a shape.
public enum PromptSaid: Sendable {
    /// What it says of itself, how a prompt's card is looked at, how it stands, and the answers the file keeps of it.
    case notice, look, standing, answers
    /// Which notes a page takes words from, and what its pulls say.
    case uses, words
}

/// What the parts have said, for one editor. What's said of a shape that's gone stays, for undo to bring back with it.
@MainActor
public final class PromptBoard {
    private unowned let editor: CanvasEditor
    /// Every page's pulls as it shows them, and how many times what one shows has changed.
    private(set) var shown = ShownPulls()
    private(set) var shownRevision = 0
    private var notices: [ShapeID: CardNotice] = [:]
    private var choosing: [ShapeID: @MainActor (CardNotice.Choice.ID) -> Void] = [:]
    private var newLines: [ShapeID: Set<Int>] = [:]
    private var joined: [ShapeID: Set<ShapeID>] = [:]
    private var editing: [ShapeID: PageEditing] = [:]
    /// The page whose words have the keyboard on its full page, which no editing session says.
    public var typedInFull: @MainActor () -> ShapeID? = { nil }
    private var turned: [ShapeID: Set<String>] = [:]
    private var found: [ShapeID: Set<String>] = [:]
    private var remarks: [ShapeID: [String: String]] = [:]
    private var runs: [ShapeID: TurnRuns] = [:]
    /// Every prompt's runs that are going or just over, as one value.
    var allRuns: [ShapeID: TurnRuns] { runs }
    private var looks: [ShapeID: ThreadLook] = [:]
    private var meant: [ShapeID: ThreadLook] = [:]
    /// Whose each turn is, and how each prompt was last said to stand.
    private var owners = TurnOwners()
    private var stood: [ShapeID: PromptStanding] = [:]
    private var reading: [ShapeID: Set<ShapeID>] = [:]
    /// The notes and frames whose words each page takes, and the pages that take each one's.
    private var uses: [ShapeID: Set<ShapeID>] = [:]
    private var users: [ShapeID: Set<ShapeID>] = [:]
    /// The answers the prompts' cards were last laid out with, and whether another file was put in place since.
    private var laidOut: KeptAnswers
    private var isFileReplaced = false
    private var listeners: [@MainActor (ShapeID, PromptSaid) -> Void] = []

    public init(editor: CanvasEditor) {
        self.editor = editor
        laidOut = editor.file[PromptAnswersProperty.self]
    }

    public func answer(to pull: String, on page: ShapeID) -> PullAnswer? { shown.answers[page]?[pull] }
    /// What a skill, a file or a prompt says of itself: of a skill, where it's saved.
    public func notice(of shape: ShapeID) -> CardNotice? { notices[shape] ?? nowhere(shape) }

    /// What a file's card says where its bytes are nowhere to be had: the board holds none of them, and its skill has no folder, or one that's
    /// known to lack it. Worked out from what the board stores whenever it's asked, so it's said however the card came to be so.
    private func nowhere(_ shape: ShapeID) -> CardNotice? {
        guard let record = editor.shape(inFile: shape), let asset = record.typed(as: SkillFile.self)?.props.asset, asset.base64 == nil, asset.size > 0,
              let skill = record.container.flatMap({ editor.shape(inFile: $0)?.typed(as: Skill.self) }),
              skill.tie == nil && skill.props.origin == nil || editor.promptParts?.folder?.lacks(shape) == true else { return nil }
        return CardNotice(Self.notOnBoard, tone: .amber)
    }

    static let notOnBoard = "Not on the board"

    /// A card that says its bytes are nowhere is laid out again where they may have turned up: it went to another skill, or its skill's folder
    /// was given or let go.
    private func sayBytes(_ changes: ChangeSet) {
        var files: Set<ShapeID> = []
        for id in changes.changed.union(changes.elsewhere) {
            guard let record = editor.shape(inFile: id) else { continue }
            if let file = record.typed(as: SkillFile.self) {
                if file.props.asset != nil, file.props.asset?.base64 == nil, changes.before(id)?.container != record.container { files.insert(id) }
            } else if let skill = record.typed(as: Skill.self) {
                let old = changes.before(id)?.typed(as: Skill.self)
                if old?.tie != skill.tie || old?.props.origin != skill.props.origin { files.formUnion(SkillContents(of: id, in: editor.file)?.files.map(\.id) ?? []) }
            }
        }
        if !files.isEmpty { editor.shapesDidChangeLayout(files) }
    }
    /// The shapes whose notice has something to choose.
    var asking: [ShapeID] { notices.compactMap { $0.value.choices.isEmpty ? nil : $0.key } }
    /// The lines of a file its folder changed, by their index: marked until the card is clicked.
    public func newLines(of file: ShapeID) -> Set<Int> { newLines[file] ?? [] }
    public func editing(of page: ShapeID) -> PageEditing? { editing[page] }
    /// A prompt's runs since its button was last pressed; none once they're over and kept.
    public func runs(of prompt: ShapeID) -> TurnRuns? { runs[prompt] }
    /// How a prompt's card is looked at.
    public func look(of prompt: ShapeID) -> ThreadLook { looks[prompt] ?? ThreadLook() }
    /// How a prompt's card is looked at for what's being done to it: `look(of:)`, unless that's done of another side or run (`meaning`).
    func aimed(at prompt: ShapeID) -> ThreadLook { meant[prompt] ?? look(of: prompt) }
    /// A prompt's card with the side of its talk that what's being done goes by.
    func shownCard(of prompt: ShapeID) -> PromptCard? {
        editor.shape(inFile: prompt)?.typed(as: PromptCard.self).map { $0.props.sided(aimed(at: prompt).showsBefore) }
    }
    /// Does `body` of another side or run than the card shows, as the full page does with a turn of Before: the card on the board stays as the
    /// person looks at it, and nothing is laid out, or made room for, by it.
    func meaning(_ prompt: ShapeID, _ change: (inout ThreadLook) -> Void, _ body: () -> Void) {
        let was = meant[prompt]
        var look = aimed(at: prompt)
        change(&look)
        meant[prompt] = look
        body()
        meant[prompt] = was
        // What was read meanwhile was of the other side.
        if look.showsBefore != aimed(at: prompt).showsBefore { editor.shapesDidChangeLayout([prompt]) }
    }
    /// The prompts of the file that were asked something.
    func asked() -> Set<ShapeID> { owners.prompts(in: editor.file) }
    /// Whether a run has a file open, or a selected prompt's last answer read it: it's lit.
    public func isRead(_ file: ShapeID) -> Bool { reading.values.contains { $0.contains(file) } }
    public func standing(of prompt: ShapeID) -> PromptStanding {
        guard let card = editor.shape(inFile: prompt)?.typed(as: PromptCard.self)?.props else { return .notRun }
        return PromptStanding(of: card, live: runs[prompt], kept: editor.file[PromptAnswersProperty.self])
    }

    /// Runs `body` as something is said that a list, a panel or a search goes by, with nothing committed to tell them.
    public func whenSaid(_ body: @escaping @MainActor (ShapeID, PromptSaid) -> Void) { listeners.append(body) }

    private func tell(_ shape: ShapeID, _ said: PromptSaid) {
        for listener in listeners { listener(shape, said) }
    }

    /// The pages that take a note's words.
    public func pages(using note: ShapeID) -> Set<ShapeID> { users[note] ?? [] }
    /// The notes whose words some page takes.
    var takenNotes: some Sequence<ShapeID> { users.keys }
    /// The notes whose words a page takes.
    public func notes(usedBy page: ShapeID) -> Set<ShapeID> { uses[page] ?? [] }

    /// The notes whose words a page takes now: what's said by each, and by a pill that names it, is made again.
    public func say(uses notes: Set<ShapeID>, of page: ShapeID) {
        let was = uses[page] ?? []
        guard was != notes else { return }
        uses[page] = notes.isEmpty ? nil : notes
        for note in was.subtracting(notes) {
            users[note]?.remove(page)
            if users[note]?.isEmpty == true { users[note] = nil }
        }
        for note in notes.subtracting(was) { users[note, default: []].insert(page) }
        usesDidChange(was.symmetricDifference(notes))
        tell(page, .uses)
    }

    /// What's said by these notes is made again, as a page that takes their words is renamed or moved.
    public func usesDidChange(_ notes: Set<ShapeID>) {
        guard !notes.isEmpty else { return }
        let standIns = notes.flatMap { editor.topology?.standIns(naming: $0) ?? [] }
        editor.adornmentsDidChange(for: notes.union(standIns))
    }

    /// All of a page's pulls at once, by their ids.
    public func say(_ answers: [String: PullAnswer], of page: ShapeID) {
        guard shown.answers[page, default: [:]] != answers else { return }
        shown.answers[page] = answers.isEmpty ? nil : answers
        // A folded page's tokens count its pulled lines.
        editor.adornmentsDidChange(for: [page])
        wordsDidChange(on: page)
    }

    /// What the note each of a page's pulls takes its words from is called, by the pulls' ids: another once it's renamed, with the words as they were.
    func say(names: [String: String], of page: ShapeID) {
        guard shown.names[page, default: [:]] != names else { return }
        shown.names[page] = names.isEmpty ? nil : names
        wordsDidChange(on: page)
    }

    private func wordsDidChange(on page: ShapeID) {
        shownRevision += 1
        editor.shapesDidChangeLayout([page])
        tell(page, .words)
    }

    /// `choose` is given the choice that's pressed.
    public func say(_ notice: CardNotice?, of shape: ShapeID, choose: @escaping @MainActor (CardNotice.Choice.ID) -> Void = { _ in }) {
        choosing[shape] = notice.map { _ in choose }
        guard notices[shape] != notice else { return }
        notices[shape] = notice
        editor.shapesDidChangeLayout([shape])
        tell(shape, .notice)
    }

    /// Presses a choice of what a shape says; nothing where it says no such thing any more.
    public func choose(_ choice: CardNotice.Choice.ID, of shape: ShapeID) {
        guard notices[shape]?.choices.contains(where: { $0.id == choice }) == true else { return }
        choosing[shape]?(choice)
    }

    /// What's said under lines of a page as they're typed, by the words of each: why a `=` couldn't be worked out.
    public func say(remarks said: [String: String], of page: ShapeID) {
        guard remarks[page, default: [:]] != said else { return }
        remarks[page] = said.isEmpty ? nil : said
        editor.shapesDidChangeLayout([page])
    }

    public func say(newLines lines: Set<Int>, of file: ShapeID) {
        guard newLines(of: file) != lines else { return }
        newLines[file] = lines.isEmpty ? nil : lines
        editor.shapesDidChangeLayout([file])
    }

    /// The cards that have joined what a page pulls since its card was last clicked: their lines are marked as a folder's new ones are.
    public func joined(_ page: ShapeID) -> Set<ShapeID> { joined[page] ?? [] }

    public func say(joined cards: Set<ShapeID>, of page: ShapeID) {
        guard joined(page) != cards else { return }
        joined[page] = cards.isEmpty ? nil : cards
        editor.shapesDidChangeLayout([page])
    }

    public func say(_ state: PageEditing?, of page: ShapeID) {
        guard editing[page] != state else { return }
        editing[page] = state
        editor.shapesDidChangeLayout([page])
    }

    public func say(_ runs: TurnRuns?, of prompt: ShapeID) {
        guard self.runs[prompt] != runs else { return }
        self.runs[prompt] = runs
        editor.shapesDidChangeLayout([prompt])
        sayStanding(of: prompt)
    }

    private func sayStanding(of prompt: ShapeID) {
        let standing = standing(of: prompt)
        guard stood[prompt] ?? .notRun != standing else { return }
        stood[prompt] = standing
        tell(prompt, .standing)
    }

    public func say(_ look: ThreadLook, of prompt: ShapeID) {
        var look = look
        // An answer with every heading closed again has none open.
        look.open = look.open.filter { !$0.value.isEmpty }
        guard self.look(of: prompt) != look else { return }
        looks[prompt] = look
        editor.shapesDidChangeLayout([prompt])
        tell(prompt, .look)
    }

    /// Changes one thing of how a card is looked at.
    public func look(at prompt: ShapeID, _ change: (inout ThreadLook) -> Void) {
        var look = look(of: prompt)
        change(&look)
        say(look, of: prompt)
    }

    /// The files a prompt lights: every one of them, or none.
    public func say(reading files: Set<ShapeID>, by prompt: ShapeID) {
        guard reading[prompt, default: []] != files else { return }
        reading[prompt] = files.isEmpty ? nil : files
        editor.setNeedsDisplay()
    }

    /// Opens or closes a section of a page that can't be written, to be read here alone: nothing is kept of it.
    func turn(_ anchor: String, of page: ShapeID) {
        turned[page, default: []].formSymmetricDifference([anchor])
        editor.shapesDidChangeLayout([page])
    }

    /// Every section as the page's record has it.
    func turnBack(_ page: ShapeID) {
        guard turned.removeValue(forKey: page) != nil else { return }
        editor.shapesDidChangeLayout([page])
    }

    /// A page as it's laid out: what its record doesn't say.
    public func reading(of page: ShapeID) -> PageReading {
        var reading = PageReading(pulls: shown.answers[page] ?? [:], newLines: newLines(of: page), notice: notice(of: page), editing: editing[page],
                                  turned: turned[page] ?? [], remarks: remarks[page] ?? [:])
        reading.names = shown.names[page] ?? [:]
        reading.joined = joined(page)
        reading.found = found[page] ?? []
        return reading
    }

    /// Which parts of a page are held open for what Find found in them.
    func say(found anchors: Set<String>, of page: ShapeID) {
        guard (found[page] ?? []) != anchors else { return }
        found[page] = anchors.isEmpty ? nil : anchors
        editor.shapesDidChangeLayout([page])
    }

    /// The file the hit Find is at is in, drawn over what it reaches: a section held open makes a card taller with nothing written.
    private(set) var foundAt: ShapeID?

    func say(foundAt file: ShapeID?) {
        guard foundAt != file else { return }
        foundAt = file
        editor.setNeedsDisplay()
    }

    /// The same of a prompt, with what the file keeps of its turns.
    func promptReading(of prompt: ShapeID, kept: KeptAnswers) -> PromptReading {
        PromptReading(look: look(of: prompt), live: runs[prompt], notice: notices[prompt], kept: kept)
    }

    // MARK: What the file keeps

    /// What was kept of shapes deleted before the file was saved is dropped once it's open: no undo step goes back that far. A repair of the file,
    /// so it's edited by it, and only where there was something to drop.
    private func fileWasReplaced() {
        isFileReplaced = false
        (owners, stood) = (TurnOwners(), [:])
        laidOut = editor.file[PromptAnswersProperty.self]
        _ = editor.scheduler.schedule(after: .zero) { [weak self] in
            guard let self, editor.canTransact else { return }
            editor.transact { $0.dropLeftOver(in: self.editor.file) }
        }
    }
}

extension PromptBoard: EditorService {
    /// A rehearsal lays its cards out as the person's editor does.
    public func rehearsalDidBegin(from source: CanvasEditor, in editor: CanvasEditor) {
        guard let board = source.promptBoard else { return }
        (shown, notices, newLines, editing, turned, remarks) = (board.shown, board.notices, board.newLines, board.editing, board.turned, board.remarks)
        (found, joined) = (board.found, board.joined)
        (runs, looks) = (board.runs, board.looks)
    }

    /// Another file put in place is heard as a board shown again, or as another.
    public func boardWillChange(from old: BoardID, to new: BoardID, in editor: CanvasEditor) { isFileReplaced = old == new }

    public func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        if isFileReplaced { fileWasReplaced() }
        owners.follow(changes, in: editor)
        var changed = changes.changed.subtracting(changes.moved).union(changes.elsewhere).filter { editor.shape(inFile: $0)?.kind == PromptCard.kind }
        if changes.fileValues.contains(PromptAnswersProperty.key) {
            let kept = editor.file[PromptAnswersProperty.self], answered = kept.changed(from: laidOut)
            laidOut = kept
            let prompts = answered.isEmpty ? [] : owners.prompts(of: answered, in: editor.file)
            if !prompts.isEmpty { editor.shapesDidChangeLayout(prompts) }
            for id in prompts { tell(id, .answers) }
            changed.formUnion(prompts)
        }
        for id in changed { sayStanding(of: id) }
        sayBytes(changes)
    }

    public func boardDidSettle(_ change: BoardChange, in editor: CanvasEditor) {
        if change.isFileReplaced { fileWasReplaced() }
    }
}

/// What a page's look and height follow from besides its record: read as a layout input, `context.layoutInput(PageReading.key, of: shape)`.
public struct PageReading: Hashable, Sendable {
    public static let key = LayoutInputKey<PageReading>("prompts.page")
    public var pulls: [String: PullAnswer]
    /// What the note each pull takes its words from is called.
    public var names: [String: String] = [:]
    public var newLines: Set<Int>
    public var notice: CardNotice?
    public var editing: PageEditing?
    /// The headings, by their anchors, open where the record has them closed, or closed where it has them open.
    public var turned: Set<String>

    /// What's said under lines, by their words.
    public var remarks: [String: String]
    /// On a full page: every line of a pull shows, where a card shows the first of them.
    public var isWhole = false

    /// The parts Find holds open for the words it found in them, by their headings' anchors, "" the lines before the first. Never kept:
    /// a closed one closes again with Find.
    public var found: Set<String> = []

    /// The cards whose pulled lines are marked new.
    public var joined: Set<ShapeID> = []

    public init(pulls: [String: PullAnswer] = [:], newLines: Set<Int> = [], notice: CardNotice? = nil, editing: PageEditing? = nil, turned: Set<String> = [],
                remarks: [String: String] = [:]) {
        self.remarks = remarks
        self.pulls = pulls
        self.newLines = newLines
        self.notice = notice
        self.editing = editing
        self.turned = turned
    }

    /// Its pulls as it shows them.
    func shown(on page: ShapeID) -> ShownPulls { ShownPulls(answers: [page: pulls], names: [page: names]) }
}

/// How a prompt's card is looked at: this editor's, and none of the file's.
public struct ThreadLook: Hashable, Sendable {
    /// Turned over, to what's sent.
    public var isTurned = false
    /// Of several runs the one that's read, by its place among the last turn's; nil for a row for each.
    public var picked: Int?
    /// The headings of long answers that are open, by the turn.
    public var open: [PartID: [String]] = [:]
    /// The folded turns that are open, and whether those past the ones with a line of their own have one too.
    public var unfolded: Set<PartID> = []
    public var showsEarlier = false
    /// The parts of what's sent whose words are open, by their places.
    public var opened: Set<Int> = []
    /// Where the talk parts, what was Before shows and not what's Now.
    public var showsBefore = false

    public init() {}
}

/// The same of a prompt's card: `context.layoutInput(PromptReading.key, of: shape)`.
public struct PromptReading: Hashable, Sendable {
    public static let key = LayoutInputKey<PromptReading>("prompts.prompt")
    public var look: ThreadLook
    public var live: TurnRuns?
    public var notice: CardNotice?
    /// Every answer the file keeps, this card's among them: one value the cards share.
    public var kept: KeptAnswers

    public init(look: ThreadLook = ThreadLook(), live: TurnRuns? = nil, notice: CardNotice? = nil, kept: KeptAnswers = KeptAnswers()) {
        self.look = look
        self.live = live
        self.notice = notice
        self.kept = kept
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(look)
        hasher.combine(live)
        hasher.combine(notice)
    }
}

/// Which prompts of the file have each turn: read once it's asked, then kept from commit to commit. A copy has the same turns.
@MainActor
struct TurnOwners {
    private var turns: [ShapeID: [PartID]]?

    mutating func prompts(in file: CanvasFile) -> Set<ShapeID> { Set(read(file).keys) }
    mutating func prompts(of asked: Set<PartID>, in file: CanvasFile) -> Set<ShapeID> { Set(read(file).filter { !asked.isDisjoint(with: $0.value) }.keys) }

    private mutating func read(_ file: CanvasFile) -> [ShapeID: [PartID]] {
        if let turns { return turns }
        var found: [ShapeID: [PartID]] = [:]
        for record in file.everyBoard.lazy.flatMap({ file[$0].shapes }) {
            guard let asked = record.typed(as: PromptCard.self)?.props.everyTurn, !asked.isEmpty else { continue }
            found[record.id] = asked.map(\.id)
        }
        turns = found
        return found
    }

    mutating func follow(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard turns != nil else { return }
        if changes.replacedDocument {
            turns = nil
            return
        }
        for id in changes.removed.union(changes.changed.subtracting(changes.moved)).union(changes.elsewhere).union(changes.added) {
            guard let asked = editor.shape(inFile: id)?.typed(as: PromptCard.self)?.props.everyTurn, !asked.isEmpty else {
                turns?[id] = nil
                continue
            }
            turns?[id] = asked.map(\.id)
        }
    }
}

extension CanvasEditor {
    public var promptBoard: PromptBoard? { service(PromptBoard.self) }
    /// Every page's pulls as it shows them.
    var shownPulls: ShownPulls { promptBoard?.shown ?? ShownPulls() }
    /// Whether a page's words are being typed in, on its card or on its full page.
    public func isTyped(in page: ShapeID) -> Bool { editingShapeID == page || promptBoard?.typedInFull() == page }
}

extension PluginRegistrar {
    /// The board the parts tell each other on, who does what, and what a page and a prompt are laid out by.
    mutating func promptBoard() {
        service { PromptBoard(editor: $0) }
        service { _ in PromptParts() }
        layoutInput(PageReading.key) { record, reading in
            guard record.kind == SkillFile.kind, var page = reading.service(PromptBoard.self)?.reading(of: record.id) else { return nil }
            // At rest it's as nobody types in it: the lines being typed are what grows it, and what makes the room. One open past where it folds
            // is as it's shown, since at rest it's folded whatever is typed.
            if reading.isResting, let typed = page.editing, !(typed.isUnfolded && typed.lines > PageEditing.foldsPast) { page.editing = nil }
            // At rest nothing is being looked for: a part opened for Find makes no room, and moves nothing.
            if reading.isResting { page.found = [] }
            return page
        }
        layoutInput(PromptReading.key) { record, reading in
            record.kind == PromptCard.kind ? reading.service(PromptBoard.self)?.promptReading(of: record.id, kept: reading.fileValue(PromptAnswersProperty.self)) : nil
        }
    }
}
