import Adornments
import Canvas
import Foundation
import Observation

/// Groups that know which pull requests they're missing, adding them, remembering what was taken off, and clearing what's finished. One per editor
/// (`editor.gitHubGroups`): the chip, the menus and the agent's commands all go through it.
@MainActor
@Observable
public final class GitHubGroups {
    @ObservationIgnored weak var editor: CanvasEditor?
    /// +1 each time what a group misses may have changed: what a view of one observes.
    public private(set) var revision = 0
    /// The question of every group of the file that has one, on any board.
    @ObservationIgnored private var questions: [ShapeID: GroupQuestion] = [:]
    /// What each kind of question misses for this account, worked out once until something it's made of changes. A nil kept is an answer.
    @ObservationIgnored var kept: [GroupQuestion.What: [PullName]?] = [:]
    /// The cards' reading this was worked out from (`GitHubBoard.revision`).
    @ObservationIgnored private var seenCards = 0
    /// A commit changed what groups miss, and the chips haven't been told.
    @ObservationIgnored private var isStale = false
    #if DEBUG
    /// How many times a question has been worked out (debug builds, for tests: a commit that changes nothing of it works out none).
    @ObservationIgnored public private(set) var judged = 0
    #endif
    /// Cards are being cleared, which isn't taking them off: nothing of them is remembered.
    @ObservationIgnored var isClearing = false

    public init(editor: CanvasEditor) {
        self.editor = editor
        index(editor.file)
        guard let board = editor.gitHub else { return }
        seenCards = board.revision
        board.follow { [weak self] _ in self?.answered() }
        askForPlate()
    }

    /// One thing a group is asked to hold: a pull request, a stack or a repository.
    public enum Item: Hashable, Sendable {
        case pull(PullName)
        case stack(StackName)
        case repository(RepoName)

        public var text: String {
            switch self {
            case .pull(let name): name.text
            case .stack(let name): name.text
            case .repository(let name): name.text
            }
        }
    }

    // MARK: Missing

    /// The pull requests `group`'s question is about that aren't in the file, the longest waiting first; nil where it has no question for this
    /// account, or it can't be told yet.
    public func missing(from group: ShapeID) -> [PullName]? {
        _ = revision
        guard let board = editor?.gitHub, let question = questions[group],
              let viewer = board.hub.viewer, question.isFor(viewer) else { return nil }
        if let known = kept[question.what] { return known }
        #if DEBUG
        judged += 1
        #endif
        let found = judge(question.what, for: viewer, board)
        kept.updateValue(found, forKey: question.what)
        return found
    }

    // MARK: Adding

    /// What an add did: the card of each thing asked for, new ones and ones that were there.
    public struct Added: Equatable, Sendable {
        public var cards: [(item: Item, card: ShapeID)] { made + there }
        /// The cards it made, and the ones the file had already.
        public var made: [(item: Item, card: ShapeID)] = []
        public var there: [(item: Item, card: ShapeID)] = []
        public init() {}
        public static func == (a: Added, b: Added) -> Bool { a.made.map(\.card) == b.made.map(\.card) && a.there.map(\.card) == b.there.map(\.card) }
    }

    /// Why nothing was added.
    public enum Refusal: Error, Equatable {
        /// The group, or the board it's on, is locked.
        case readOnly
        /// More than are added at once (`most`).
        case tooMany
        /// The shape named isn't one that holds others.
        case noGroup
    }

    /// The most added at once.
    public static let most = 10

    // MARK: What was taken off

    /// What was taken off this file, and when, the latest first. A pull request that's on the file again isn't held as removed.
    public var removed: [(name: String, at: Date)] {
        _ = revision
        guard let editor, let board = editor.gitHub else { return [] }
        return editor.file[GitHubRemoved.self]
            .filter { entry in PullName(entry.name).map { !board.hasCard($0) } ?? true }
            .sorted { ($1.at, $0.name) < ($0.at, $1.name) }
            .map { ($0.name, $0.at) }
    }

    // MARK: Clearing

    /// Whether a finished card can be cleared.
    public enum Clearing: Equatable, Sendable {
        case ready
        /// It finished today.
        case tomorrow
        /// Something of the person's is on it: said in words, and the shape that keeps it.
        case kept(String, ShapeID?)
    }

    // MARK: Following

    private func index(_ file: CanvasFile) {
        questions = [:]
        for board in file.everyBoard {
            for record in file[board].shapes { if let question = record[GroupAsks.self] { questions[record.id] = question } }
        }
    }

    /// GitHub said something new.
    private func answered() {
        seenCards = editor?.gitHub?.revision ?? seenCards
        kept = [:]
        askForPlate()
        tellGroups()
    }

    /// What's on the person's plate is wanted only while a group asks about this account, or it isn't known yet whose it is.
    private func askForPlate() {
        guard let board = editor?.gitHub else { return }
        if !questions.isEmpty { board.hub.load() }
        func isWanted() -> Bool { questions.values.contains { question in board.hub.viewer.map { question.isFor($0) } ?? true } }
        board.wantsPlate = isWanted()
    }

    private func tellGroups() {
        revision += 1
        if !questions.isEmpty { editor?.adornmentsDidChange(for: Set(questions.keys)) }
    }
}

extension GitHubGroups: EditorService {
    public func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        var changed = changes.fileValues.contains(GitHubRemoved.key)
        if changes.replacedDocument {
            index(editor.file)
            changed = true
        } else {
            for ids in [changes.edited, changes.removed, changes.elsewhere] {
                for id in ids {
                    let question = editor.file.record(id)?[GroupAsks.self]
                    guard question != questions[id] else { continue }
                    questions[id] = question
                    changed = true
                }
            }
        }
        // The cards' index has taken the commit in once it's asked for.
        if let cards = editor.gitHub?.revision, cards != seenCards {
            seenCards = cards
            changed = true
        }
        guard changed else { return }
        kept = [:]
        isStale = true
    }

    public func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard isStale else { return }
        isStale = false
        askForPlate()
        tellGroups()
    }
}

extension CanvasEditor {
    public var gitHubGroups: GitHubGroups? { service(GitHubGroups.self) }
}
