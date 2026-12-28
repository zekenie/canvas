import Canvas
import Foundation

// What an agent may be asked about a card: which one it is, and, for landing, everything a verdict is worked out from. The commands, the
// menu and the panel all read it here, so none of them goes by anything another doesn't.

extension GitHubLink {
    /// What the card of `record` is of, for what an agent reads and may be let do; nil for one that's named nothing yet, for a search, which
    /// is nothing to act on, and for any other shape.
    @MainActor
    init?(card record: AnyShapeRecord) {
        if let name = record.typed(as: PullRequestCard.self)?.props.pull {
            self = .pull(name)
        } else if let name = record.typed(as: StackCard.self)?.props.of {
            self = .stack(name)
        } else if let name = record.typed(as: RepositoryCard.self)?.props.repo {
            self = .repository(name)
        } else {
            return nil
        }
    }

    /// Nil for a search.
    var repo: RepoName? {
        switch self {
        case .pull(let name): name.repo
        case .stack(let name): name.pull.repo
        case .repository(let name): name
        case .search: nil
        }
    }
}

extension ShapeCapability {
    /// The kit's kinds that are of something: what an agent reads, and what it may be let act on. A search is neither.
    static let gitHubCards = ShapeCapability("of the GitHub kit's cards") {
        [PullRequestCard.kind, StackCard.kind, RepositoryCard.kind].contains($0.kind)
    }
}

/// The landing of a pull request's card, or a stack's: who was asked, and what's known now.
@MainActor
struct Landing {
    let board: GitHubBoard
    /// What the card is called, which its answer is kept by.
    let name: String
    /// The pull request, or the stack with its rows.
    let wants: GitHubWants
    /// Nil for a pull request's card.
    let stack: Known<StackFacts>?
    /// Its pull requests, the lowest first: a stack's rows, or the one.
    let pulls: [PullName]
    /// The names of the file's cards of the same stack, this one's first: an answer about it is written on each, so that none of them says yes
    /// while another is stopped.
    let names: [String]

    /// Nil for a repository's card, and a search's.
    init?(_ card: GitHubLink, on board: GitHubBoard) {
        let hub = board.hub
        self.board = board
        switch card {
        case .pull(let pull):
            name = pull.text
            wants = GitHubWants(pulls: [pull])
            stack = nil
            pulls = [pull]
            names = [name]
        case .stack(let stacked):
            let known = hub.known(stacked)
            name = stacked.text
            wants = GitHubWants(stacks: [stacked])
            stack = known
            pulls = known.facts?.rows.map(\.name) ?? [stacked.pull]
            let own = name.lowercased()
            names = [name] + board.stacks(namedBy: pulls).map(\.text).filter { $0.lowercased() != own }
        case .repository, .search:
            return nil
        }
    }

    /// What was answered for this card; a yes doesn't stand while another card of the same stack says no, or is paused.
    var answer: Answer<LandYes> {
        let own = board.landing(card: name)
        guard case .yes = own else { return own }
        let others = names.dropFirst().map { board.landing(card: $0) }
        return others.first { $0 == .no || $0 == .paused } ?? own
    }

    /// The pull requests still to go in, each as it's known.
    var open: [(name: PullName, known: Known<PullFacts>)] {
        let merged = Set((stack?.facts?.rows ?? []).filter { $0.state != .open }.map(\.name))
        return pulls.filter { !merged.contains($0) }.map { ($0, board.hub.known($0)) }
            .filter { $0.known.facts.map { $0.state == .open } ?? true }
    }

    /// The branch the next of them goes into, whose checks the verdict goes by.
    var base: BaseBranch? {
        open.first.flatMap { next in next.known.facts.map { BaseBranch($0.base, of: next.name.repo) } }
    }

    var verdict: LandVerdict {
        let hub = board.hub
        let rows = pulls.map { hub.known($0) }
        let base = base.map { hub.branch($0.name, of: $0.repository) } ?? .waiting
        return Verdicts.land(stack: stack, rows: rows, base: base, answer: answer, viewer: hub.viewer,
                             noticed: Dictionary(pulls.map { ($0, hub.noticed($0)) }) { first, _ in first }, now: hub.now)
    }

    /// The branch it all goes into: the stack's, or the one pull request's.
    var destination: String? { stack?.facts?.base ?? open.first?.known.facts?.base }

    /// A yes given now: to the commits the card shows of what's still to go in, and to where they go.
    var yes: LandYes {
        let commits = open.compactMap { row in row.known.facts.map { (row.name, $0.head) } }
        return LandYes(commits: Dictionary(commits) { first, _ in first }, base: destination, at: board.hub.now)
    }

    /// Whether a yes stands that would still land the next of them, whatever was pushed above it since.
    var landsNext: Bool {
        guard case .yes(let yes) = answer, let next = open.first?.known.facts, let said = yes.commit(of: next.name) else { return false }
        if let agreed = yes.base, agreed != destination { return false }
        return TurnRule.onlyGitHubPushed(from: said, to: next, in: stack?.facts)
    }

    /// Whether something was pushed since a yes that stands, other than what GitHub pushed itself as a lower one merged.
    var hasNewCommits: Bool {
        guard case .yes(let yes) = answer else { return false }
        return open.contains { row in
            guard let pull = row.known.facts, let said = yes.commit(of: row.name) else { return true }
            return !TurnRule.onlyGitHubPushed(from: said, to: pull, in: stack?.facts)
        }
    }

    /// Whether a yes could ever count here: the person's own open pull request, in no stack of GitHub's, or a stack of GitHub's whose next to
    /// merge is theirs, with everything still to go in known.
    var takesYes: Bool {
        guard let viewer = board.hub.viewer else { return false }
        let open = open
        guard let next = open.first?.known.facts, next.author.isLogin(viewer), open.allSatisfy({ $0.known.facts != nil }) else { return false }
        guard let stack else { return next.stack == nil }
        return stack.facts?.isGitHubs == true
    }

    /// Writes `answer` on every card of the stack. False where it couldn't be kept.
    @discardableResult
    func set(_ answer: Answer<LandYes>, byAgent: Bool) -> Bool {
        names.reduce(true) { board.setLanding(answer, card: $1, byAgent: byAgent) && $0 }
    }
}
