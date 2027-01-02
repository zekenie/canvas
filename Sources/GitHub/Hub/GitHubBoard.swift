import Adornments
import Canvas
import CoreGraphics
import Foundation
import Observation
import TableOfContents

/// The board file's own identity, which answers kept on this Mac are by: written with the first one, so a file has none until somebody is
/// asked. It stays with the file through saves, renames and copies, and means nothing on another Mac.
public enum GitHubBoardID {}

extension GitHubBoardID: FileProperty {
    public static let key: PropertyKey = "github-board"
    public static var defaultValue: String { "" }
}

/// An editor's own reading of the hub: which pull requests, stacks, repositories and searches its file has, and what each card says. Lends it to the
/// kit's drawing, panels, chips and commands (`editor.gitHub`). Facts never change the document. It asks for nothing where the editor answers
/// at once (a picture, a rehearsal).
///
/// A pull request card's `headline`, and an item's, is written only in the step of a change somebody else made: what's learned from GitHub alone dirties no file.
@MainActor
@Observable
public final class GitHubBoard {
    @ObservationIgnored public let hub: GitHubHub
    @ObservationIgnored private weak var editor: CanvasEditor?
    /// +1 each time what a card here says may have changed: what a view of one observes.
    public private(set) var revision = 0

    /// What a card is, and what of it decides what's asked.
    private struct Card: Equatable {
        enum Subject: Equatable {
            case pull(PullName)
            case stack(StackName)
            case repository(RepoName)
            case search(SearchText)
            case item(ItemName)
        }
        var subject: Subject
        /// The other pull requests its line names.
        var lined: [PullName] = []
        /// The repository whose main branch it says something of: a repository's card its own, another's where its line names it.
        var main: RepoName?
        var headline = ""
    }

    private struct Kept {
        var record: AnyShapeRecord
        var minute: Int
        var face: CardFace
    }

    /// The kit's cards over every board of the file.
    @ObservationIgnored private var cards: [ShapeID: Card] = [:]
    /// The cards a pull request's facts show on: its own, the stack's that names it, and those whose lines do.
    @ObservationIgnored private var naming: [PullName: Set<ShapeID>] = [:]
    @ObservationIgnored private var stackCards: Set<ShapeID> = []
    @ObservationIgnored private var faces: [ShapeID: Kept] = [:]
    @ObservationIgnored private var lease: GitHubLease?
    @ObservationIgnored private var tick: ScheduledTask?
    /// Cards whose headline isn't the title GitHub gave.
    @ObservationIgnored private var oldHeadlines: Set<ShapeID> = []
    @ObservationIgnored private var isAgents = true
    @ObservationIgnored private var isWriting = false
    @ObservationIgnored private var unwatched: Set<ShapeID> = []
    @ObservationIgnored private var bases: Set<BaseBranch> = []
    @ObservationIgnored private var followers: [@MainActor (Set<ShapeID>) -> Void] = []

    /// Whether what's on the person's plate is wanted here: while a group with a question is open, or an agent asks.
    @ObservationIgnored public var wantsPlate = false {
        didSet { if wantsPlate != oldValue { showWants() } }
    }

    public init(hub: GitHubHub, editor: CanvasEditor) {
        self.hub = hub
        self.editor = editor
        index(editor.file)
        showWants()
    }

    isolated deinit {
        tick?.cancel()
        if let lease { hub.release(lease) }
    }

    /// What a plugin registers so every editor of the app reads `hub`.
    public static func register(_ hub: GitHubHub, into registrar: inout PluginRegistrar) {
        registrar.declare(file: GitHubBoardID.self)
        registrar.service { GitHubBoard(hub: hub, editor: $0) }
    }

    /// Calls `body` after GitHub's answers changed what cards here say, with those cards: none for a change of the plate alone.
    public func follow(_ body: @escaping @MainActor (Set<ShapeID>) -> Void) { followers.append(body) }

    // MARK: Faces

    /// What the card of `record` says now; nil for a shape that is none of the kit's, or hasn't been named yet. Kept until what it's worked out
    /// from changes, so a frame that draws it works nothing out.
    public func face(of record: AnyShapeRecord) -> CardFace? {
        _ = revision
        let now = hub.now, minute = Int((now.timeIntervalSince1970 / 60).rounded(.down))
        if let kept = faces[record.id], kept.minute == minute, kept.record == record { return kept.face }
        guard let face = workedOut(record, now: now) else { return nil }
        faces[record.id] = Kept(record: record, minute: minute, face: face)
        return face
    }

    private func workedOut(_ record: AnyShapeRecord, now: Date) -> CardFace? {
        let viewer = hub.viewer, known = hub.reading
        func line(_ says: String?, _ about: String?, on subject: Says.Subject) -> String? {
            guard let says, !says.isEmpty,
                  Says.shows(about, on: subject, pull: { known.answer($0) }, repo: { known.answer($0) }, noticed: known.noticed,
                             noticedOnMain: { self.hub.store.repositories[$0.key]?.noticed ?? Noticed() }) else { return nil }
            return says
        }
        if let card = record.typed(as: PullRequestCard.self)?.props, let name = card.pull {
            return Faces.pull(name, headline: card.headline, known.answer(name), viewer: viewer, noticed: known.noticed(name), in: known.stack(with: name),
                              says: line(card.says, card.saysAbout, on: .pull(name)), now: now)
        }
        if let card = record.typed(as: StackCard.self)?.props, let name = card.of {
            let stack = known.answer(name), rows = stack.facts?.rows.map(\.name) ?? []
            return Faces.stack(name, heading: card.heading, stack, rows: rows.map { known.answer($0) }, viewer: viewer,
                               noticed: Dictionary(rows.map { ($0, known.noticed($0)) }) { first, _ in first },
                               says: line(card.says, card.saysAbout, on: .stack(name, rows: rows)), now: now)
        }
        if let card = record.typed(as: RepositoryCard.self)?.props, let name = card.repo {
            return Faces.repository(name, known.answer(name), says: line(card.says, card.saysAbout, on: .repository(name)), now: now)
        }
        if let query = record.typed(as: SearchCard.self)?.props.query { return Faces.search(hub.answer(query), now: now) }
        if let card = record.typed(as: ItemCard.self)?.props, let name = card.link {
            return Faces.item(name, headline: card.headline, known.answer(name), viewer: viewer, now: now)
        }
        return nil
    }

    /// Works out again the faces kept of `ids`, and returns those that now say something else.
    private func reworked(_ ids: some Sequence<ShapeID>) -> (changed: Set<ShapeID>, tinted: Bool) {
        var changed: Set<ShapeID> = [], tinted = false
        let now = hub.now, minute = Int((now.timeIntervalSince1970 / 60).rounded(.down))
        for id in ids {
            guard let kept = faces[id] else { continue }
            let record = editor?.file.record(id) ?? kept.record
            guard let face = workedOut(record, now: now) else {
                faces[id] = nil
                changed.insert(id)
                continue
            }
            faces[id] = Kept(record: record, minute: minute, face: face)
            if face != kept.face { changed.insert(id) }
            if face.isYours != kept.face.isYours { tinted = true }
        }
        return (changed, tinted)
    }

    private func redraw(_ ids: Set<ShapeID>, tinted: Bool) {
        guard let editor else { return }
        revision += 1
        #if DEBUG
        redrawn = ids
        #endif
        if !ids.isEmpty {
            editor.adornmentsDidChange(for: ids)
            editor.contentsLinesDidChange(for: ids)
            editor.setNeedsDisplay()
        }
        if tinted { editor.shapeTintsDidChange() }
        for follower in followers { follower(ids) }
    }

    #if DEBUG
    /// The cards the last change drew again (debug builds, for tests).
    @ObservationIgnored public private(set) var redrawn: Set<ShapeID> = []
    #endif

    private func heard(_ changes: GitHubChanges) {
        var affected: Set<ShapeID> = []
        if changes.everything {
            affected = Set(cards.keys)
        } else {
            for name in changes.pulls { affected.formUnion(naming[name] ?? []) }
            if !changes.pulls.isEmpty {
                affected.formUnion(stackCards.filter { !changes.pulls.isDisjoint(with: rows(of: $0)) })
            }
            if !changes.repositories.isEmpty {
                affected.formUnion(cards.filter { $0.value.main.map(changes.repositories.contains) == true }.keys)
            }
            if !changes.searches.isEmpty {
                affected.formUnion(cards.filter { if case .search(let text) = $0.value.subject { changes.searches.contains(text) } else { false } }.keys)
            }
            if !changes.items.isEmpty {
                affected.formUnion(cards.filter { if case .item(let name) = $0.value.subject { changes.items.contains(name) } else { false } }.keys)
            }
            affected.formUnion(changes.cards.filter { cards[$0] != nil })
        }
        for id in affected { judgeHeadline(id) }
        guard !affected.isEmpty || changes.plate else { return }
        // A card never drawn has no face to hold this against; its pill and chips are made again all the same.
        let (_, tinted) = reworked(affected)
        redraw(affected, tinted: tinted)
    }

    // MARK: As something to find

    /// The pull requests, repositories and the rest with cards in this file, as what somebody may mean: at most `most`, each once.
    func finds(most: Int) -> [GitHubFind] {
        var found: [GitHubFind] = [], seen: Set<GitHubLink> = []
        for id in cards.keys.sorted(by: { $0.description < $1.description }) where found.count < most {
            let link: GitHubLink? = switch cards[id]?.subject {
            case .pull(let name): .pull(name)
            case .repository(let name): .repository(name)
            case .item(let name) where name.isAsked: .item(name)
            case .stack, .search, .item, nil: nil
            }
            if let link, seen.insert(link).inserted, let find = find(link) { found.append(find) }
        }
        return found
    }

    /// `link` with what's known of it; nil for a search, which is no one thing.
    func find(_ link: GitHubLink) -> GitHubFind? {
        switch link {
        case .pull(let name):
            guard let facts = hub.answer(name).facts else { return GitHubFind(link, title: "", detail: "pull request") }
            let state = facts.isDraft && facts.state == .open ? "draft" : "\(facts.state)"
            return GitHubFind(link, title: facts.title, detail: "pull request, \(state), by \(facts.author.login), branch \(facts.headBranch)")
        case .stack(let name):
            let rows = hub.answer(name).facts?.rows.map(\.name.text) ?? [name.pull.text]
            return GitHubFind(link, title: "", detail: "stack of pull requests: \(rows.joined(separator: " + "))")
        case .repository: return GitHubFind(link, title: "", detail: "repository")
        case .item(let name):
            let facts = hub.answer(name).facts
            return GitHubFind(link, title: facts?.title ?? "", detail: [name.word(facts), facts?.by.map { "by \($0)" }].compactMap { $0 }.joined(separator: ", "))
        case .search: return nil
        }
    }

    // MARK: The index

    private func card(_ record: AnyShapeRecord) -> Card? {
        func lined(_ about: String?, _ repo: RepoName, but own: PullName?) -> [PullName] {
            AboutToken.all(in: about)?.compactMap { $0.number.map { PullName(repo: repo, number: $0) } }.filter { $0 != own } ?? []
        }
        func main(_ about: String?, of repo: RepoName) -> RepoName? {
            AboutToken.all(in: about)?.contains { $0.number == nil } == true ? repo : nil
        }
        switch record.kind {
        case PullRequestCard.kind:
            guard let props = record.typed(as: PullRequestCard.self)?.props, let name = props.pull else { return nil }
            return Card(subject: .pull(name), lined: lined(props.saysAbout, name.repo, but: name), main: main(props.saysAbout, of: name.repo),
                        headline: props.headline)
        case StackCard.kind:
            guard let props = record.typed(as: StackCard.self)?.props, let name = props.of else { return nil }
            return Card(subject: .stack(name), lined: lined(props.saysAbout, name.pull.repo, but: nil),
                        main: main(props.saysAbout, of: name.pull.repo))
        case RepositoryCard.kind:
            guard let props = record.typed(as: RepositoryCard.self)?.props, let name = props.repo else { return nil }
            return Card(subject: .repository(name), lined: lined(props.saysAbout, name, but: nil), main: name)
        case SearchCard.kind:
            return record.typed(as: SearchCard.self)?.props.query.map { Card(subject: .search($0)) }
        case ItemCard.kind:
            guard let props = record.typed(as: ItemCard.self)?.props, let name = props.link else { return nil }
            return Card(subject: .item(name), headline: props.headline)
        default:
            return nil
        }
    }

    private func index(_ file: CanvasFile) {
        cards = [:]
        naming = [:]
        stackCards = []
        oldHeadlines = []
        for board in file.everyBoard {
            for record in file[board].shapes { if let card = card(record) { keep(card, as: record.id) } }
        }
    }

    private func names(_ card: Card) -> [PullName] {
        switch card.subject {
        case .pull(let name): [name] + card.lined
        case .stack(let name): [name.pull] + card.lined
        case .repository, .search, .item: card.lined
        }
    }

    private func keep(_ card: Card, as id: ShapeID) {
        cards[id] = card
        for name in names(card) { naming[name, default: []].insert(id) }
        if case .stack = card.subject { stackCards.insert(id) }
        judgeHeadline(id)
    }

    private func drop(_ id: ShapeID) {
        guard let card = cards.removeValue(forKey: id) else { return }
        for name in names(card) {
            naming[name]?.remove(id)
            if naming[name]?.isEmpty == true { naming[name] = nil }
        }
        stackCards.remove(id)
        oldHeadlines.remove(id)
        faces[id] = nil
    }

    /// Takes in what a shape is now; true where that changed what's asked or written.
    private func follow(_ id: ShapeID, in file: CanvasFile) -> Bool {
        let record = file.record(id), new = record.flatMap { card($0) }
        guard new != cards[id] else { return false }
        drop(id)
        if let new { keep(new, as: id) }
        return true
    }

    private func rows(of id: ShapeID) -> [PullName] {
        guard case .stack(let name)? = cards[id]?.subject else { return [] }
        return hub.answer(name).facts?.rows.map(\.name) ?? [name.pull]
    }

    /// Everything the file's cards want asked.
    public var wants: GitHubWants {
        var wants = wants(of: cards.keys)
        wants.branches = bases
        wants.plate = wantsPlate
        return wants
    }

    /// What those cards show, with what their lines are about too or without.
    func wants(of ids: some Sequence<ShapeID>, lines: Bool = true) -> GitHubWants {
        var wants = GitHubWants()
        for card in ids.compactMap({ cards[$0] }) {
            if lines {
                wants.pulls.formUnion(card.lined)
                if let main = card.main { wants.repositories.insert(main) }
            }
            switch card.subject {
            case .pull(let name): wants.pulls.insert(name)
            case .stack(let name): wants.stacks.insert(name)
            case .repository(let name): wants.repositories.insert(name)
            case .search(let text): wants.searches.insert(text)
            case .item(let name): if name.isAsked { wants.items.insert(name) }
            }
        }
        return wants
    }

    /// The order a file reads in: board by board, back to front.
    private func inOrder(_ ids: some Collection<ShapeID>) -> [ShapeID] {
        guard let file = editor?.file, ids.count > 1 else { return Array(ids) }
        let boards = Dictionary(uniqueKeysWithValues: file.everyBoard.enumerated().map { ($0.element, $0.offset) })
        func place(_ id: ShapeID) -> (Int, Int) {
            guard let board = file.board(containing: id) else { return (.max, .max) }
            return (boards[board] ?? .max, file[board].index(of: id) ?? .max)
        }
        return ids.map { ($0, place($0)) }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// The pull request cards that are `name`, on any board of the file.
    public func cards(of name: PullName) -> [ShapeID] {
        inOrder((naming[name] ?? []).filter { cards[$0]?.subject == .pull(name) })
    }

    public func cards(of text: SearchText) -> [ShapeID] {
        inOrder(cards.filter { $0.value.subject == .search(text) }.map(\.key))
    }

    public func cards(of name: RepoName) -> [ShapeID] {
        inOrder(cards.filter { $0.value.subject == .repository(name) }.map(\.key))
    }

    /// Every pull request and stack card of the file, in the order it reads.
    public var cardShapes: [ShapeID] {
        inOrder(cards.filter {
            switch $0.value.subject {
            case .pull, .stack: true
            case .repository, .search, .item: false
            }
        }.map(\.key))
    }

    /// The first stack card of `name`, whatever its rows are now.
    public func card(ofStack name: StackName) -> ShapeID? {
        inOrder(stackCards.filter { cards[$0]?.subject == .stack(name) }).first
    }

    /// The first stack card with `name` among its rows.
    public func stackCard(holding name: PullName) -> ShapeID? {
        inOrder(stackCards.filter { rows(of: $0).contains(name) }).first
    }

    /// What the stack cards of the file are of, where that's one of `names`: the cards of one stack, by whichever of its rows each is named.
    public func stacks(namedBy names: some Sequence<PullName>) -> [StackName] {
        let names = Set(names)
        return stackCards.compactMap { if case .stack(let name)? = cards[$0]?.subject, names.contains(name.pull) { name } else { nil } }
    }

    /// Whether the file has it already, as a card or a stack card's row.
    public func hasCard(_ name: PullName) -> Bool {
        !cards(of: name).isEmpty || stackCards.contains { rows(of: $0).contains(name) }
    }

    /// Whether every stack card's rows are known, so what isn't on the file can be told.
    public var knowsEveryStack: Bool {
        stackCards.allSatisfy { id in
            guard case .stack(let name)? = cards[id]?.subject else { return true }
            return switch hub.answer(name) {
            case .facts: true
            case .trouble(let trouble, let last): last != nil || trouble == .notFound
            case .waiting: false
            }
        }
    }

    // MARK: Asking

    private func showWants() {
        guard let editor, !editor.answersAtOnce else { return }
        let wants = wants
        guard !wants.isEmpty else {
            if let lease {
                hub.release(lease)
                self.lease = nil
                tick?.cancel()
                tick = nil
            }
            return
        }
        if let lease { return hub.show(wants, on: lease) }
        let new = hub.lease(scheduler: editor.scheduler, isSeen: { [weak editor] in editor.map { $0.viewportSize != .zero } ?? false },
                            heard: { [weak self] in self?.heard($0) })
        lease = new
        // What was kept from before is in by now.
        for id in cards.keys { judgeHeadline(id) }
        hub.show(wants, on: new)
        scheduleTick()
    }

    /// Watches the checks of a branch a stack goes into, for as long as this board is open.
    public func watchBase(_ branch: String, of repository: RepoName) {
        if bases.insert(BaseBranch(branch, of: repository)).inserted { showWants() }
    }

    /// Asks everything this file shows, now, and with `plate` what's on the person's plate: see `GitHubHub.refresh`.
    public func refresh(within: Duration, plate: Bool = false) async -> Bool {
        var wants = wants
        if plate { wants.plate = true }
        return await hub.refresh(wants, within: within)
    }

    /// A minute on: ages have moved, and an agent may be overdue. Nothing is asked.
    private func scheduleTick() {
        tick = editor?.scheduler.schedule(after: .seconds(60)) { [weak self] in self?.ticked() }
    }

    private func ticked() {
        scheduleTick()
        guard let editor, editor.viewportSize != .zero else { return }
        var (changed, tinted) = reworked(Array(faces.keys))
        let overdue = Set(cards.keys.filter { nobodyWatching(card: $0) != nil })
        changed.formUnion(overdue.symmetricDifference(unwatched))
        unwatched = overdue
        if !changed.isEmpty { redraw(changed, tinted: tinted) }
    }

    /// Since when nobody has watched a card an agent said it would: nil while one does, once unwatched, and once it has all merged.
    public func nobodyWatching(card id: ShapeID) -> Date? {
        guard let visit = hub.visit(card: id), hub.now >= visit.isOverdueFrom, let card = cards[id] else { return nil }
        let names: [PullName] = switch card.subject {
        case .pull(let name): [name]
        case .stack: rows(of: id)
        case .repository, .search, .item: []
        }
        if !names.isEmpty, names.allSatisfy({ hub.answer($0).facts?.state == .merged }) { return nil }
        return visit.at
    }

    // MARK: Headlines

    /// What GitHub calls it, for a card that keeps that.
    private func title(of subject: Card.Subject) -> String? {
        switch subject {
        case .pull(let name): hub.store.pulls[name.key]?.facts?.title
        case .item(let name): name.ownTitle == nil ? hub.store.items[name.key]?.facts?.title : nil
        case .stack, .repository, .search: nil
        }
    }

    private func judgeHeadline(_ id: ShapeID) {
        if let card = cards[id], let title = title(of: card.subject), title != card.headline {
            oldHeadlines.insert(id)
        } else {
            oldHeadlines.remove(id)
        }
    }

    private func writeHeadlines() {
        guard let editor else { return }
        let byAgent = isAgents
        isAgents = true
        let writing: [(ShapeID, BoardID, String)] = oldHeadlines.compactMap { id in
            guard let board = editor.file.board(containing: id), let title = (cards[id]?.subject).flatMap(title) else { return nil }
            return (id, board, title)
        }
        guard !writing.isEmpty else { return }
        isWriting = true
        defer { isWriting = false }
        editor.transact(on: editor.undoHistory.openBoard ?? editor.board) { transaction in
            transaction.byAgent = byAgent
            // A locked card keeps what it has, and isn't shaken for it.
            for (id, board, title) in writing where !transaction.isReadOnly(id, on: board) {
                transaction.update(inFile: id) {
                    $0.modify(as: PullRequestCard.self) { $0.props.headline = title }
                    $0.modify(as: ItemCard.self) { $0.props.headline = title }
                }
            }
        }
    }

    // MARK: Answers

    /// The file's identity, nil while nothing was ever answered on it.
    public var fileID: String? {
        guard let id = editor?.file[GitHubBoardID.self], !id.isEmpty else { return nil }
        return id
    }

    /// What was answered about landing a card, by its name (`acme/shop#447 stack`, `acme/shop#431`).
    public func landing(card: String) -> Answer<LandYes> {
        _ = revision
        hub.load()
        guard let id = fileID, let account = hub.viewer else { return .never }
        return hub.answers.landing(card: card, board: id, account: account)
    }

    /// What was answered about re-running checks here, for one repository or (nil) the board.
    public func rerunning(_ repository: RepoName?) -> Answer<RerunYes> {
        _ = revision
        hub.load()
        guard let id = fileID, let account = hub.viewer else { return .never }
        return hub.answers.rerunning(repository: repository, board: id, account: account)
    }

    /// Keeps an answer about landing; `.never` takes it back. False where it couldn't be kept: whose account it is isn't known, or nothing
    /// can be written now.
    @discardableResult
    public func setLanding(_ answer: Answer<LandYes>, card: String, byAgent: Bool = false) -> Bool {
        var taking = false
        if case .never = answer { taking = true }
        return set(taking: taking, named: "Land When Green", byAgent: byAgent) { id, account, name in
            hub.answers.set(answer, card: card, board: id, boardName: name, account: account, at: hub.now)
        }
    }

    /// Keeps an answer about re-running, for one repository or (nil) the board; `.never` takes it back.
    @discardableResult
    public func setRerunning(_ answer: Answer<RerunYes>, repository: RepoName?, byAgent: Bool = false) -> Bool {
        var taking = false
        if case .never = answer { taking = true }
        return set(taking: taking, named: "Re-run Flaky Checks", byAgent: byAgent) { id, account, name in
            hub.answers.set(answer, repository: repository, board: id, boardName: name, account: account, at: hub.now)
        }
    }

    private func set(taking: Bool, named step: String, byAgent: Bool, _ keep: (String, String, String) -> Bool) -> Bool {
        guard let editor else { return false }
        hub.load()
        // Nothing to take back writes nothing.
        if taking, fileID == nil { return true }
        guard let account = hub.viewer else { return false }
        if fileID == nil {
            guard editor.canTransact else { return false }
            editor.transact(step) { transaction in
                transaction.byAgent = byAgent
                transaction.setFileValue(GitHubBoardID.self, to: UUID().uuidString)
            }
        }
        guard let id = fileID, keep(id, account, editor.rootName) else { return false }
        revision += 1
        hub.answersChanged()
        return true
    }
}

/// One a step: the headlines are written as the step somebody's change opened closes.
private struct HeadlinesKey: Hashable {}

extension GitHubBoard: EditorService {
    public func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        let file = editor.file
        var changed = false
        if changes.replacedDocument {
            let before = cards
            index(file)
            faces = faces.filter { cards[$0.key] != nil }
            changed = cards != before
        } else {
            for ids in [changes.edited, changes.removed, changes.elsewhere] {
                for id in ids where follow(id, in: file) { changed = true }
            }
        }
        guard changed else { return }
        showWants()
        revision += 1
    }

    public func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        // An undo and a file read again bring cards back as they were kept, and write nothing.
        guard !isWriting, !oldHeadlines.isEmpty, !changes.restoredStep, !changes.replacedDocument, !editor.answersAtOnce else { return }
        isAgents = isAgents && changes.byAgent
        editor.undoHistory.finishing(HeadlinesKey()) { [weak self] in self?.writeHeadlines() }
    }
}

extension CanvasEditor {
    /// What GitHub says of the cards here. Nil without the GitHub plugin.
    public var gitHub: GitHubBoard? { service(GitHubBoard.self) }
}
