import Canvas
import Foundation
import Queries
import QueryLanguage

// Which pull requests a group's question is about and the file doesn't have: from what's on the person's plate, judged on whole facts by the
// same rule that says whose turn a card is.

extension GitHubGroups {
    /// What a question of `what` misses; nil until the plate is known, every stack card's rows are, and every candidate can be judged.
    func judge(_ what: GroupQuestion.What, for viewer: String, _ board: GitHubBoard) -> [PullName]? {
        let hub = board.hub, known = hub.reading
        guard let editor, let plate = hub.plate, board.knowsEveryStack else { return nil }
        let queries = editor.queries, entries: [Plate.Entry]
        var question: ShapeQuestion?
        switch what {
        case .mine: entries = plate.mine
        // A team's requests alone are never asked of the person.
        case .reviews: entries = plate.asked + plate.reviewed
        case .query(let text):
            guard let read = try? queries?.question(text) else { return nil }
            (question, entries) = (read, plate.everyone)
        }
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
            guard facts.state == .open else { continue }
            let isOwn = facts.author.isLogin(viewer)
            if let question {
                // The card it would have, asked as one on the board is: by the name its facts are kept under, whatever GitHub calls it now.
                let card = AnyShapeRecord(ShapeRecord(PullRequestCard(pull: entry.name, headline: facts.title)))
                guard let isMeant = queries?.judge(question, of: card) else { return nil }
                if !isMeant { continue }
            } else if isOwn != (what == .mine) {
                continue
            }
            guard let turn = known.turn(of: facts, named: entry.name, in: known.stack(with: entry.name)) else { return nil }
            if what == .reviews, turn.whose != .yours { continue }
            if let gone = removed.last(where: { $0.matches(id: entry.id, name: entry.name) }),
               !Self.isAskedAgain(facts, isOwn: isOwn, of: viewer, since: gone.at) { continue }
            found.append((facts.name, turn.since ?? facts.createdAt))
        }
        return found.sorted { ($0.since, $0.name) < ($1.since, $1.name) }.map(\.name)
    }

    /// Whether something was asked of the person after they took it off: a review asked of them by name, or, on their own, changes.
    private static func isAskedAgain(_ pull: PullFacts, isOwn: Bool, of viewer: String, since gone: Date) -> Bool {
        isOwn ? pull.reviews.contains { $0.says == .changesRequested && !$0.by.isBot && !$0.by.isLogin(viewer) && $0.at > gone }
            : (pull.asked + pull.askedBefore).contains { ask in ask.of.isPerson(viewer) && ask.at.map { $0 > gone } == true }
    }

    /// Why a group's question can't be asked, in words: a query this app can't read. Nil for one that can.
    public func refusal(of question: GroupQuestion) -> String? {
        guard case .query(let text) = question.what else { return nil }
        guard let queries = editor?.queries else { return "This app has no queries" }
        do throws(QueryError) { _ = try queries.question(text) } catch { return error.hint.map { "\(error.message) \($0)" } ?? error.message }
        return nil
    }
}
