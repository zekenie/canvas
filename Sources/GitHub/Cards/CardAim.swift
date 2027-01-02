import Canvas
import CoreGraphics
import Selection

// Which card a link comes to: a pull request in a stack is that stack, which only GitHub can say; and a shape made into it, where it stands.

/// The card a link comes to, and the row of it that was asked for.
struct CardAim: Hashable {
    var link: GitHubLink
    /// The pull request asked for, in its stack's card.
    var row: PullName?

    init(_ link: GitHubLink, row: PullName? = nil) {
        self.link = link
        self.row = row
    }
}

extension GitHubHub {
    /// How long a link waits to be told whether it's in a stack.
    static let aimWait: Duration = .seconds(8)

    /// What `link` comes to by what's known; nil where GitHub has to be asked.
    private func knownAim(of link: GitHubLink) -> CardAim? {
        switch link {
        case .pull(let name):
            let stack = StackName(name)
            return answer(stack).facts.map { $0.rows.count > 1 } == true ? CardAim(.stack(stack), row: name) : nil
        case .item(let item):
            guard case .issue = item.thing else { return CardAim(link) }
            return answer(item).facts?.isPull == false ? CardAim(link) : nil
        case .stack, .repository, .search: return CardAim(link)
        }
    }

    /// What `link` comes to, GitHub asked where that isn't known: what it says itself where GitHub gives no answer. `isNumber` for a name typed
    /// (`acme/shop#460`), whose number may be an issue's.
    func aim(of link: GitHubLink, isNumber: Bool = false) async -> CardAim {
        if let known = knownAim(of: link) { return known }
        switch link {
        case .pull(let name):
            if isNumber {
                let issue = ItemName(.issue(name.number), in: name.repo)
                _ = await refresh(GitHubWants(items: [issue]), within: Self.aimWait)
                if answer(issue).facts?.isPull == false { return CardAim(.item(issue)) }
            }
            _ = await refresh(GitHubWants(stacks: [StackName(name)]), within: Self.aimWait)
            return knownAim(of: link) ?? CardAim(link)
        case .item(let item):
            _ = await refresh(GitHubWants(items: [item]), within: Self.aimWait)
            guard answer(item).facts?.isPull == true, let repo = item.repo, case .issue(let number) = item.thing else { return CardAim(link) }
            return await aim(of: .pull(PullName(repo: repo, number: number)))
        case .stack, .repository, .search: return CardAim(link)
        }
    }
}

extension GitHubHub {
    /// Whether GitHub says there's no such repository, or none this account can see; false where it says nothing.
    func isMissing(_ repo: RepoName) async -> Bool {
        if answer(repo).facts == nil { _ = await refresh(GitHubWants(repositories: [repo]), within: Self.aimWait) }
        return if case .trouble(.notFound, _) = answer(repo) { true } else { false }
    }
}

extension CanvasEditor {
    /// Makes the shape `id` the card `aim` says, where it stands, or takes it away where its board has that card already: which card that is, or nil
    /// where the board takes no change. Inside a transaction's own step.
    func settle(_ id: ShapeID, as aim: CardAim, in transaction: inout Transaction, on board: BoardID) -> ShapeID? {
        guard let old = transaction.document[id], !isReadOnly(id) else { return nil }
        if let existing = card(of: aim.link, on: board, besides: id) {
            transaction.delete([id])
            return existing
        }
        guard var record = newCard(of: aim.link), let corner = old.box?.origin else { return nil }
        record.box?.origin = corner
        transaction.makesRoom(for: id)
        return transaction.turn(id, into: record) ? id : nil
    }

    /// Selects a card on the board shown, by the row asked for where it has it.
    func select(_ id: ShapeID, row: PullName?) {
        selectedShapeIDs = [id]
        if let row { selectItems([AnyHashable(row)], of: id) }
    }
}

/// Per editor: cards made into others once GitHub, or the model, has said which they are, seconds after the step that put them down: in that step
/// where nothing was done since, and else in one of its own, so undoing what was done since never takes them back. They wait out a press, and
/// anything there is to redo. Nobody's selection moves but the card's own.
@MainActor
final class CardLandings {
    private struct Waiting {
        let aim: CardAim
        let mark: Int?
        let step: String
        let refused: (@MainActor () -> Void)?
    }

    private weak var editor: CanvasEditor?
    private var waiting: [ShapeID: Waiting] = [:]
    private var trying: ScheduledTask?

    init(editor: CanvasEditor) { self.editor = editor }

    isolated deinit { trying?.cancel() }

    /// Makes the shape `id` the card `aim` says, after the step `mark` names, or in one called `step`. `refused`: run where it can't be
    /// changed (it was locked since), so it stays what it is.
    func land(_ id: ShapeID, as aim: CardAim, after mark: Int?, named step: String, refused: (@MainActor () -> Void)? = nil) {
        waiting[id] = Waiting(aim: aim, mark: mark, step: step, refused: refused)
        settle()
    }

    private func settle() {
        trying?.cancel()
        trying = nil
        guard let editor else { return }
        for (id, waits) in waiting {
            guard let board = editor.file.board(containing: id) else {
                waiting[id] = nil
                continue
            }
            guard editor.session == nil, editor.canTransact else { continue }
            let wasSelected = editor.selectedShapeIDs == [id]
            var card: ShapeID?, ran = false
            editor.byItself {
                _ = editor.undoHistory.follow(waits.mark, as: waits.step) {
                    ran = true
                    card = editor.transact(on: board) { editor.settle(id, as: waits.aim, in: &$0, on: board) } ?? nil
                }
            }
            guard ran else { continue }
            waiting[id] = nil
            guard let card else {
                waits.refused?()
                continue
            }
            if wasSelected { editor.select(card, row: waits.aim.row) }
        }
        if !waiting.isEmpty { trying = editor.scheduler.schedule(after: .seconds(1)) { [weak self] in self?.settle() } }
    }
}

extension CardLandings: EditorService {}

/// Per editor: the pull requests and issues just pasted, each made its stack's card once GitHub says it's in one, or a pull request's where the
/// number is one's. Only what this paste put down: a card that was there, or that anybody else makes, stays what it is.
@MainActor
final class PastedLinks {
    private weak var editor: CanvasEditor?
    /// What the paste under way may put down; a single link's, whose row is selected.
    private var expected: Set<GitHubLink> = []
    private var single: PullName?
    private var asking: [ShapeID: Task<Void, Never>] = [:]

    init(editor: CanvasEditor) { self.editor = editor }

    isolated deinit { for task in asking.values { task.cancel() } }

    /// Links are about to be put down as cards.
    func expect(_ links: [GitHubLink]) {
        expected = Set(links.filter { link in
            switch link {
            case .pull: true
            case .item(let item): if case .issue = item.thing { true } else { false }
            case .stack, .repository, .search: false
            }
        })
        single = if links.count == 1, case .pull(let name) = links[0] { name } else { nil }
        guard let editor, !expected.isEmpty else { return }
        // The paste is over by then, whether or not it changed the board.
        _ = editor.scheduler.schedule(after: .zero) { [weak self] in self?.pasteIsOver() }
    }

    private func pasteIsOver() {
        if let single, let editor, let card = editor.selectedShapeIDs.first, editor.selectedShapeIDs.count == 1, editor.document[card]?.kind == StackCard.kind,
           editor.card(of: .stack(StackName(single))) == card { editor.select(card, row: single) }
        expected = []
        single = nil
    }

    private func ask(_ link: GitHubLink, for id: ShapeID) {
        guard let editor, let hub = editor.gitHub?.hub, !editor.answersAtOnce else { return }
        let mark = editor.undoHistory.stepMark
        asking[id] = Task { [weak self] in
            let aim = await hub.aim(of: link)
            guard let self, !Task.isCancelled else { return }
            self.asking[id] = nil
            guard aim.link != link else { return }
            self.editor?.service(CardLandings.self)?.land(id, as: aim, after: mark, named: "Paste \(CardPaste.name)")
        }
    }
}

extension PastedLinks: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        for id in changes.removed { asking.removeValue(forKey: id)?.cancel() }
        guard !expected.isEmpty else { return }
        for id in changes.added {
            if let link = editor.file.record(id).flatMap({ GitHubLink(saidBy: $0) }), expected.contains(link) { ask(link, for: id) }
        }
    }
}
