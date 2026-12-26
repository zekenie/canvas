import Canvas
import Foundation

// Which pull requests a group's question is about and the file doesn't have: from what's on the person's plate, judged on whole facts by the
// same rule that says whose turn a card is.

extension GitHubGroups {
    /// What a question of `what` misses; nil until the plate is known, every stack card's rows are, and every candidate can be judged.
    func judge(_ what: GroupQuestion.What, for viewer: String, _ board: GitHubBoard) -> [PullName]? {
        let hub = board.hub
        guard let editor, let plate = hub.plate, board.knowsEveryStack else { return nil }
        // A team's requests alone are never asked of the person.
        let entries = what == .mine ? plate.mine : plate.asked + plate.reviewed
        let removed = editor.file[GitHubRemoved.self]
        var seen: Set<PullName> = [], found: [(name: PullName, since: Date)] = []
        for entry in entries where seen.insert(entry.name).inserted && !board.hasCard(entry.name) {
            let facts: PullFacts
            switch hub.answer(entry.name) {
            case .facts(let known, _): facts = known
            case .trouble(.notFound, _): continue
            case .trouble(_, let last):
                guard let last else { return nil }
                facts = last
            case .waiting: return nil
            }
            guard facts.state == .open, facts.author.isLogin(viewer) == (what == .mine) else { continue }
            let stack = hub.answer(StackName(entry.name)).facts.flatMap { stack in stack.rows.contains { $0.name == entry.name } ? stack : nil }
            let turn = TurnRule.turn(of: facts, viewer: viewer, noticed: hub.store.pulls[entry.name.key]?.noticed ?? Noticed(), in: stack)
            if what == .reviews, turn.whose != .yours { continue }
            if let gone = removed.last(where: { $0.matches(id: entry.id, name: entry.name) }),
               !Self.isAskedAgain(facts, what, of: viewer, since: gone.at) { continue }
            found.append((facts.name, turn.since ?? facts.createdAt))
        }
        return found.sorted { ($0.since, $0.name) < ($1.since, $1.name) }.map(\.name)
    }

    /// Whether something was asked of the person after they took it off: a review asked of them by name, or, on their own, changes.
    private static func isAskedAgain(_ pull: PullFacts, _ what: GroupQuestion.What, of viewer: String, since gone: Date) -> Bool {
        switch what {
        case .reviews:
            (pull.asked + pull.askedBefore).contains { ask in ask.of.isPerson(viewer) && ask.at.map { $0 > gone } == true }
        case .mine:
            pull.reviews.contains { $0.says == .changesRequested && !$0.by.isBot && !$0.by.isLogin(viewer) && $0.at > gone }
        }
    }
}
