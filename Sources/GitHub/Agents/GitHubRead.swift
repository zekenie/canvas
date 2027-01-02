import Canvas
import CanvasRPC
import Foundation
import Queries
import Selection
import Titles
import Topology

// `canvas github`'s answer: the cards of the file, the groups they're in, what was taken off and what's on the person's plate. Whose turn it
// is, the line and since when are the card's own, and every verdict is `Verdicts`'. What strangers wrote (a title, a check's name, a login)
// is a string in the JSON and nowhere else.

/// A card of the kit's that has been named, wherever it is in the file.
struct GitHubCardShape {
    let record: AnyShapeRecord
    let link: GitHubLink
    let boardID: BoardID

    var id: ShapeID { record.id }

    /// Every one of the file, board by board, back to front.
    @MainActor
    static func all(in editor: CanvasEditor) -> [GitHubCardShape] {
        editor.file.everyBoard.flatMap { board in
            editor.file[board].shapes.compactMap { record in GitHubLink(card: record).map { GitHubCardShape(record: record, link: $0, boardID: board) } }
        }
    }
}

@MainActor
struct GitHubRead {
    let editor: CanvasEditor
    let board: GitHubBoard
    /// When it asked GitHub: a verdict is a yes only where all it goes by was confirmed since, though what's known is minutes old. Each card
    /// by itself, as one that gets no answer says nothing of the others.
    var asked: Date?
    var hub: GitHubHub { board.hub }

    // MARK: Names of things

    static func id(_ id: ShapeID) -> String { "#\(id)" }

    /// What a group is called; `#<id>` for one with no name.
    func title(of id: ShapeID) -> String {
        editor.file.record(id).flatMap { editor.registry.title(of: $0) }.flatMap { $0.isEmpty ? nil : $0 } ?? Self.id(id)
    }

    /// The group a shape is in, or the shape whose board it's drawn on.
    func group(of id: ShapeID) -> ShapeID? { editor.topology?.parent(of: id) }

    static func date(_ date: Date) -> JSON { .string(date.ISO8601Format()) }

    func rerunState(of repo: RepoName) -> String { Self.said(board.rerunning(repo)) }

    static func said<Yes>(_ answer: Answer<Yes>) -> String {
        switch answer {
        case .never: "never asked"
        case .yes: "yes"
        case .no: "no"
        case .paused: "paused"
        }
    }

    // MARK: A pull request

    /// `name` as it's known, as a stack's row or a card of its own says it: `face` is what the card shows, or what it would.
    func pull(_ name: PullName, in stack: StackFacts?, face: CardFace? = nil) -> [String: JSON] {
        let known = hub.known(name)
        var answer: [String: JSON] = ["name": .string(name.text)]
        let face = face ?? Faces.pull(name, headline: "", known, viewer: hub.viewer, noticed: hub.noticed(name), in: stack, now: hub.now)
        guard let pull = known.facts, !isGone(known) else {
            answer["trouble"] = .string(trouble(face))
            return answer
        }
        answer["name"] = .string(pull.name.text)
        answer["title"] = .string(pull.title)
        answer["author"] = .string(pull.author.login)
        said(face, turn: hub.reading.turn(of: pull, named: name, in: stack)?.whose, into: &answer)
        answer["state"] = .string(pull.state.rawValue)
        if pull.state == .open, pull.isDraft { answer["draft"] = true }
        answer["head"] = .string(pull.head)
        answer["base"] = .string(pull.base)
        let isOpen = pull.state == .open
        if isOpen, pull.hasConflicts { answer["conflicts"] = true }
        if isOpen, pull.isBehind { answer["behind"] = true }
        answer["checks"] = .object(checks(of: pull, name, known))
        if !pull.reviews.isEmpty { answer["reviews"] = .array(pull.reviews.map { .string("\($0.by.login): \(Self.verdict($0.says))") }) }
        let waited = isOpen ? pull.asked.compactMap(\.of.waitedOn) : []
        if !waited.isEmpty { answer["waitingOn"] = .array(waited.map { .string($0) }) }
        let asks = isOpen ? hub.viewer.map { TurnRule.asks(of: pull, viewer: $0) } ?? [] : []
        if !asks.isEmpty { answer["asks"] = .array(asks.map(Self.ask)) }
        answer["about"] = .string(Says.token(for: pull).text)
        return answer
    }

    /// GitHub no longer has it, or this account can't see it: what was known of it isn't told.
    private func isGone<Facts>(_ known: Known<Facts>) -> Bool {
        if case .trouble(.notFound, _) = known { true } else { false }
    }

    private func trouble(_ face: CardFace) -> String { face.lines.first?.words ?? CardWords.waiting }

    private func said(_ face: CardFace, turn: Turn.Whose?, into answer: inout [String: JSON]) {
        if let turn { answer["turn"] = .string(turn.rawValue) }
        if let line = face.lines.first {
            answer["line"] = .string(line.words)
            if let since = line.trailing { answer["since"] = .string(since) }
        }
    }

    private static func verdict(_ verdict: Review.Verdict) -> String {
        switch verdict {
        case .approved: "approved"
        case .changesRequested: "changes requested"
        case .commented: "commented"
        case .dismissed: "dismissed"
        }
    }

    private static func ask(_ word: WaitingWord) -> JSON {
        var ask: [String: JSON] = ["by": .string(word.by)]
        if let id = word.id { ask[word.what == .review ? "review" : "comment"] = .number(Double(id)) }
        if word.what == .onLine { ask["onLine"] = true }
        if word.isOutsiders { ask["outsider"] = true }
        return .object(ask)
    }

    private func checks(of pull: PullFacts, _ name: PullName, _ known: Known<PullFacts>) -> [String: JSON] {
        var checks: [String: JSON] = ["passed": .number(Double(pull.checks.passed)), "running": .number(Double(pull.checks.running))]
        if pull.checks.waitsSince != nil { checks["waitingForApproval"] = true }
        let later = Faces.passedLater(pull, noticed: hub.noticed(pull.name))
        if !later.isEmpty { checks["onSecondTry"] = .array(later.map { .string($0.name) }) }
        let failed = pull.checks.failed
        if !failed.isEmpty {
            let answer = board.rerunning(pull.name.repo)
            checks["failed"] = .array(failed.map { check in
                var row = Self.check(check)
                switch Verdicts.rerun(check, of: known, answer: answer) {
                case .yes: row["rerun"] = isConfirmed(GitHubWants(pulls: [name])) ? true : ["no": "what's known of it isn't fresh"]
                case .no(let why): row["rerun"] = ["no": .string(why)]
                }
                return .object(row)
            })
        }
        return checks
    }

    private static func check(_ check: Check) -> [String: JSON] {
        var row: [String: JSON] = ["name": .string(check.name)]
        if let job = check.job { row["job"] = .number(Double(job)) }
        if let run = check.run { row["run"] = .number(Double(run)) }
        if let attempt = check.attempt { row["attempt"] = .number(Double(attempt)) }
        return row
    }

    // MARK: Cards

    func card(_ card: GitHubCardShape) -> JSON {
        var answer: [String: JSON]
        let face = board.face(of: card.record)
        switch card.link {
        case .pull(let name): answer = pullCard(card, name, face)
        case .stack(let name): answer = stackCard(card, name, face)
        case .repository(let name): answer = repositoryCard(card, name, face)
        case .search(let search): answer = ["name": .string(search.text)]
        case .item(let item): answer = ["name": .string(item.text)]
        }
        answer["id"] = .string(Self.id(card.id))
        answer["kind"] = .string(card.record.kind.rawValue)
        if let group = group(of: card.id) { answer["in"] = .string(title(of: group)) }
        if editor.selectedShapeIDs.contains(card.id) { answer["selected"] = true }
        return .object(answer)
    }

    /// The file's searches, each what it's for and how many it finds: what they are is `canvas github search`'s to say, as it may be many.
    /// `ids`: those of them alone, where a query says which.
    func searches(among ids: Set<ShapeID>?) -> [JSON] {
        editor.file.everyBoard.flatMap { editor.file[$0].shapes }.compactMap { record in
            guard ids?.contains(record.id) != false, let search = record.typed(as: SearchCard.self)?.props.query else { return nil }
            var answer: [String: JSON] = ["id": .string(Self.id(record.id)), "search": .string(search.text)]
            let known = hub.known(search)
            if let facts = known.facts { answer["count"] = .number(Double(facts.count)) } else { answer["trouble"] = .string(trouble(Faces.search(known, now: hub.now))) }
            if let group = group(of: record.id) { answer["in"] = .string(title(of: group)) }
            if editor.selectedShapeIDs.contains(record.id) { answer["selected"] = true }
            return .object(answer)
        }
    }

    /// What a search found, in GitHub's order, each with its card where it has one.
    func found(_ facts: SearchFacts) -> JSON {
        .array(facts.found.map { found in
            var row: [String: JSON] = ["name": .string(found.name.text), "title": .string(found.title), "is": .string(found.name.isIssue ? "issue" : "pull request"),
                                       "state": .string(Self.state(found.state)), "updatedAt": Self.date(found.updatedAt)]
            if let card = found.name.pull.flatMap({ board.cards(of: $0).first }) { row["card"] = .string(Self.id(card)) }
            return .object(row)
        })
    }

    private static func state(_ state: SearchFacts.Found.State) -> String {
        switch state {
        case .open, .draft, .merged, .closed: state.rawValue
        case .done: "closed"
        case .notPlanned: "closed as not planned"
        }
    }

    /// What only a card has, beside what GitHub says of it.
    private func kept(_ card: GitHubCardShape, _ face: CardFace?, says: String?, into answer: inout [String: JSON]) {
        if let says, !says.isEmpty { answer["says"] = ["text": .string(says), "shows": .bool(face?.says != nil)] }
        switch editor.gitHubGroups?.clearing(of: card.id) {
        case .ready?: answer["clear"] = true
        case .tomorrow?: answer["clear"] = ["no": "from tomorrow"]
        case .kept(let why, let id)?:
            var keeps: [String: JSON] = ["no": .string(why)]
            if let id { keeps["id"] = .string(Self.id(id)) }
            answer["clear"] = .object(keeps)
        case nil: break
        }
        if let visit = hub.visit(card: card.id) { answer["watching"] = ["last": Self.date(visit.at), "everyMinutes": .number((visit.every / 60).rounded())] }
    }

    private func pullCard(_ card: GitHubCardShape, _ name: PullName, _ face: CardFace?) -> [String: JSON] {
        let known = hub.known(name)
        var answer = pull(name, in: hub.reading.stack(with: name), face: face)
        guard let facts = known.facts, !isGone(known), let props = card.record.typed(as: PullRequestCard.self)?.props else { return answer }
        kept(card, face, says: props.says, into: &answer)
        if let drawn = props.drawn, !drawn.isEmpty {
            answer["drawing"] = ["at": .string(drawn), "behind": .bool(!facts.head.hasPrefix(drawn) && !drawn.hasPrefix(facts.head))]
        }
        if facts.state == .open, facts.stack == nil, hub.viewer.map(facts.author.isLogin) == true, let landing = Landing(card.link, on: board) {
            answer["land"] = land(landing)
        }
        return answer
    }

    /// Whether all of `wants` was confirmed since this read asked; true for one that asked nothing.
    private func isConfirmed(_ wants: GitHubWants) -> Bool { asked.map { hub.isWhole(wants, since: $0) } ?? true }

    private func land(_ landing: Landing) -> JSON {
        switch landing.verdict {
        case .yes(let pull, _, _, _) where !isConfirmed(landing.wants):
            // The one that isn't, where it's one above.
            ["no": [.string("what's known of \((landing.pulls.first { !isConfirmed(GitHubWants(pulls: [$0])) } ?? pull).short) isn't fresh")]]
        case .yes where landing.base.map({ !isConfirmed(GitHubWants(branches: [$0])) }) ?? true:
            ["no": [.string("what's known of \(landing.base?.name ?? "where it goes") isn't fresh")]]
        case .yes(let pull, let commit, let method, let inStack):
            ["number": .number(Double(pull.number)), "sha": .string(commit), "method": .string(method), "inStack": .bool(inStack)]
        case .no(let reasons):
            ["no": .array(reasons.map { .string($0) })]
        }
    }

    private func stackCard(_ card: GitHubCardShape, _ name: StackName, _ face: CardFace?) -> [String: JSON] {
        let props = card.record.typed(as: StackCard.self)?.props
        var answer: [String: JSON] = ["name": .string(name.text)]
        if let heading = props?.heading, !heading.isEmpty { answer["heading"] = .string(heading) }
        let known = hub.known(name)
        guard let stack = known.facts, !isGone(known) else {
            answer["trouble"] = .string(face.map(trouble) ?? CardWords.waiting)
            return answer
        }
        answer["merged"] = .string("\(stack.rows.count { $0.state == .merged }) of \(stack.rows.count)")
        if let face { said(face, turn: hub.reading.whose(stack), into: &answer) }
        answer["rows"] = .array(stack.rows.map { .object(pull($0.name, in: stack)) })
        if !stack.isGitHubs { answer["byHand"] = true }
        kept(card, face, says: props?.says, into: &answer)
        if stack.next != nil, let landing = Landing(card.link, on: board) { answer["land"] = land(landing) }
        return answer
    }

    private func repositoryCard(_ card: GitHubCardShape, _ name: RepoName, _ face: CardFace?) -> [String: JSON] {
        var answer: [String: JSON] = ["name": .string(name.text)]
        let known = hub.known(name)
        guard let repository = known.facts, !isGone(known), let face else {
            answer["trouble"] = .string(face.map(trouble) ?? CardWords.waiting)
            return answer
        }
        said(face, turn: repository.main.checks.failed.isEmpty ? .theirs : .yours, into: &answer)
        answer["head"] = .string(repository.main.head)
        let failed = repository.main.checks.failed
        if !failed.isEmpty {
            answer["failed"] = .array(failed.map { check in
                var row = Self.check(check)
                row["rerun"] = ["no": "only a pull request's own checks"]
                return .object(row)
            })
        }
        if let release = repository.release { answer["latestRelease"] = ["tag": .string(release.tag), "at": Self.date(release.at)] }
        answer["open"] = .number(Double(repository.open))
        answer["about"] = .string(Says.token(for: repository).text)
        kept(card, face, says: card.record.typed(as: RepositoryCard.self)?.props.says, into: &answer)
        return answer
    }

    // MARK: Groups, what was taken off and the plate

    /// The file's groups that hold a card, and, `asking`, those with a question.
    func groupShapes(holding cards: [GitHubCardShape], asking: Bool = true) -> [(id: ShapeID, asks: GroupQuestion?)] {
        // A card's own board has it as its parent too, and that's no group: a group is on the board its cards are on.
        let holding = Set(cards.compactMap { card in
            group(of: card.id).flatMap { editor.file.board(containing: $0) == card.boardID ? $0 : nil }
        })
        return editor.file.everyBoard.flatMap { board in
            editor.file[board].shapes.compactMap { record in
                let asks = record[GroupAsks.self]
                return asking && asks != nil || holding.contains(record.id) ? (record.id, asks) : nil
            }
        }
    }

    func group(_ group: (id: ShapeID, asks: GroupQuestion?)) -> JSON {
        var answer: [String: JSON] = ["id": .string(Self.id(group.id)), "name": .string(title(of: group.id))]
        if let asks = group.asks {
            answer["asks"] = .string(asks.text)
            if let why = editor.gitHubGroups?.refusal(of: asks) { answer["trouble"] = .string(why) }
            if let missing = editor.gitHubGroups?.missing(from: group.id) { answer["more"] = .array(missing.map { .object(listed($0, title: nil)) }) }
        }
        return .object(answer)
    }

    /// One that's on no card here, as a list of them says it.
    private func listed(_ name: PullName, title: String?) -> [String: JSON] {
        let facts = pull(name, in: hub.known(name).facts?.stack)
        var answer = facts.filter { ["name", "title", "author", "turn", "line", "since", "about", "trouble"].contains($0.key) }
        if answer["title"] == nil, let title { answer["title"] = .string(title) }
        return answer
    }

    var removed: [JSON] {
        (editor.gitHubGroups?.removed ?? []).map { ["name": .string($0.name), "at": Self.date($0.at)] }
    }

    /// What's on the person's plate, each pull request once: their own, asked of them, reviewed by them, asked of a team of theirs. With a
    /// question, those it means, and by name those it can't be told of yet.
    func plate(_ plate: Plate, _ question: ShapeQuestion? = nil) -> JSON {
        var seen: Set<PullName> = [], left: Set<PullName> = [], unknown: [JSON] = []
        if let question {
            for entry in plate.everyone where !left.contains(entry.name) {
                let card = PullRequestCard(pull: entry.name, headline: hub.known(entry.name).facts?.title ?? entry.title)
                let isMeant = editor.queries?.judge(question, of: AnyShapeRecord(ShapeRecord(card)))
                if isMeant == true { continue }
                left.insert(entry.name)
                if isMeant == nil { unknown.append(.string(entry.name.text)) }
            }
        }
        func entries(_ entries: [Plate.Entry]) -> JSON {
            .array(entries.filter { !left.contains($0.name) && seen.insert($0.name).inserted }.map { entry in
                var answer = listed(entry.name, title: entry.title)
                if let stack = stack(holding: entry.name) { answer["stack"] = .string(stack.text) }
                if board.hasCard(entry.name) { answer["onBoard"] = true }
                return .object(answer)
            })
        }
        let yours = entries(plate.mine), asked = entries(plate.asked), reviewed = entries(plate.reviewed), team = entries(plate.team)
        var answer: [String: JSON] = ["askedOfYou": asked, "reviewedByYou": reviewed, "yours": yours, "askedOfYourTeam": team]
        if plate.isCut { answer["cut"] = true }
        if !unknown.isEmpty { answer["unanswered"] = .array(unknown) }
        return .object(answer)
    }

    /// The name a stack card of `pull`'s stack has here, else the one a new one would: by its lowest.
    private func stack(holding pull: PullName) -> StackName? {
        if let card = board.stackCard(holding: pull), let name = editor.file.record(card)?.typed(as: StackCard.self)?.props.of { return name }
        return hub.known(pull).facts?.stack?.rows.first.map { StackName($0.name) }
    }
}
