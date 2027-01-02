import Foundation

/// What's known of GitHub at a moment: what the hub keeps, whose account it is and why nothing can be asked. A value, read the same by the hub,
/// a board's cards and a query off the main actor, so none of them reads a fact another way.
struct GitHubKnowledge: Sendable {
    let store: HubStore
    let trouble: GitHubTrouble?
    let viewer: String?
    let now: Date

    func answer(_ name: PullName) -> Known<PullFacts> {
        guard let entry = store.pulls[name.key] else { return trouble.map { .trouble($0, last: nil) } ?? .waiting }
        // What's merged stays so.
        if let facts = entry.facts, facts.state == .merged { return .facts(facts, asOf: nil) }
        return known(entry.facts, confirmed: entry.confirmedAt, isAsked: entry.isAsked, isMissing: entry.missedAt != nil,
                     isUnanswered: entry.unansweredAt != nil, freshFor: entry.facts?.state == .closed ? Self.closedFreshFor : Self.freshFor)
    }

    func answer(_ name: RepoName) -> Known<RepoFacts> {
        guard let entry = store.repositories[name.key] else { return trouble.map { .trouble($0, last: nil) } ?? .waiting }
        return known(entry.facts, confirmed: entry.confirmedAt, isAsked: entry.isAsked, isMissing: entry.missedAt != nil,
                     isUnanswered: entry.unansweredAt != nil)
    }

    func answer(_ text: SearchText) -> Known<SearchFacts> {
        guard let entry = store.searches[text.text] else { return trouble.map { .trouble($0, last: nil) } ?? .waiting }
        return known(entry.facts, confirmed: entry.confirmedAt, isAsked: entry.isAsked, isMissing: false, isUnanswered: entry.unansweredAt != nil)
    }

    func answer(_ name: ItemName) -> Known<ItemFacts> {
        // A page is only its link: there's nothing of it to know.
        guard name.isAsked else { return .facts(ItemFacts(title: name.ownTitle ?? ""), asOf: nil) }
        guard let entry = store.items[name.key] else { return trouble.map { .trouble($0, last: nil) } ?? .waiting }
        return known(entry.facts, confirmed: entry.confirmedAt, isAsked: entry.isAsked, isMissing: entry.missedAt != nil, isUnanswered: entry.unansweredAt != nil)
    }

    func answer(_ name: StackName) -> Known<StackFacts> {
        if let entry = stackEntry(holding: name.pull), let facts = entry.facts {
            // What has all merged stays so.
            if facts.rows.allSatisfy({ $0.state == .merged }) { return .facts(facts, asOf: nil) }
            // A stack of GitHub's is said by its pull requests, and one that has merged is never asked again: the pulse of a row that
            // hasn't, and is still in it, says so too.
            let rows = facts.isGitHubs ? facts.rows.filter { $0.state != .merged }.compactMap { store.pulls[$0.name.key] }
                .filter { $0.facts?.stack?.id == facts.id } : []
            let confirmed = (rows.filter(\.isAsked).compactMap(\.confirmedAt) + [entry.confirmedAt].compactMap { $0 }).max()
            return known(facts, confirmed: confirmed, isAsked: entry.isAsked, isMissing: false, isUnanswered: entry.unansweredAt != nil,
                         freshFor: facts.next == nil ? Self.closedFreshFor : Self.freshFor)
        }
        if trouble == nil, store.stacks[name.pull.key]?.unansweredAt != nil { return .trouble(.tooMuch, last: nil) }
        switch answer(name.pull) {
        case .facts(let facts, let asOf):
            return facts.stack.map { .facts($0, asOf: asOf) } ?? .waiting
        case .trouble(let trouble, let last):
            return .trouble(trouble, last: last?.stack)
        case .waiting:
            return .waiting
        }
    }

    /// The stack kept that holds `name`: the one asked by it, else any with it as a row.
    func stackEntry(holding name: PullName) -> StackEntry? {
        if let entry = store.stacks[name.key], entry.facts != nil { return entry }
        return store.stacks.values.filter { $0.facts?.rows.contains { $0.name == name } == true }
            .max { ($0.factsAt ?? .distantPast) < ($1.factsAt ?? .distantPast) }
    }

    /// Older than this, facts say when they're from: longer than any ordinary wait between two askings.
    private static let freshFor: TimeInterval = 600
    /// The same for what has closed, which has no pulse: a little over the sweep, the only time it's asked.
    private static let closedFreshFor = Pace.sweep + 60

    func known<Facts: Equatable & Sendable>(_ facts: Facts?, confirmed: Date?, isAsked: Bool, isMissing: Bool, isUnanswered: Bool,
                                            freshFor: TimeInterval = GitHubKnowledge.freshFor) -> Known<Facts> {
        if isMissing { return .trouble(.notFound, last: facts) }
        if let trouble {
            switch trouble {
            case .offline, .server, .tooMuch: return facts.map { .facts($0, asOf: confirmed) } ?? .trouble(trouble, last: nil)
            default: return .trouble(trouble, last: facts)
            }
        }
        if isUnanswered { return .trouble(.tooMuch, last: facts) }
        guard let facts else { return .waiting }
        let isFresh = isAsked && confirmed.map { now.timeIntervalSince($0) <= freshFor } == true
        return .facts(facts, asOf: isFresh ? nil : confirmed)
    }

    // MARK: Read together

    func noticed(_ name: PullName) -> Noticed { store.pulls[name.key]?.noticed ?? Noticed() }

    /// The stack a pull request is in, where it's known and has it.
    func stack(with name: PullName) -> StackFacts? {
        answer(StackName(name)).facts.flatMap { stack in stack.rows.contains { $0.name == name } ? stack : nil }
    }

    /// Whose turn it is on `pull`, asked for by `name`, in the stack it's read in; nil until it's known whose account this is.
    func turn(of pull: PullFacts, named name: PullName, in stack: StackFacts?) -> Turn? {
        viewer.map { TurnRule.turn(of: pull, viewer: $0, noticed: noticed(name), in: stack ?? pull.stack) }
    }

    /// Whose turn a stack is: the person's where any of its open pull requests is, else whose its next one is. Nil where that isn't known.
    func whose(_ stack: StackFacts) -> Turn.Whose? {
        guard viewer != nil else { return nil }
        guard stack.next != nil else { return .done }
        let turns = stack.rows.filter { $0.state == .open }.map { row in answer(row.name).facts.flatMap { turn(of: $0, named: row.name, in: stack)?.whose } }
        return turns.contains(.yours) ? .yours : turns.first ?? nil
    }

    /// Whether every open pull request of a stack has said how it is: until then one of them may yet be the person's turn.
    func knowsEveryRow(of stack: StackFacts) -> Bool { stack.rows.allSatisfy { $0.state != .open || answer($0.name).facts != nil } }
}
