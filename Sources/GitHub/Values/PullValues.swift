import Canvas
import CanvasRPC
import Foundation
import Queries

// What GitHub says of a card, as values with names: what `canvas query` tests, counts and adds up (`pull-request[turn=yours][checks=failed]`),
// what formulas read (`sum(inside.additions)`) and what a group's question asks of the person's plate. Read off what the hub keeps, as the
// card's own face and `canvas github` are, and by the same rules: whose turn it is is `TurnRule`'s. No board keeps any of it (`LiveValues`).
//
// What nobody has said yet is said to be so, never read as nothing. What this Mac may let an agent do (a merge, checks run again) is no value:
// a verdict is `canvas github`'s alone to give, fresh, of one card.

/// How a commit's checks stand, in a word: the worst first, as a card says them.
enum ChecksWord: String, CaseIterable {
    case failed, waiting, running, passed
}

extension Checks {
    /// Nil for a commit with none that say anything.
    var word: ChecksWord? {
        if !failed.isEmpty { return .failed }
        if waitsSince != nil { return .waiting }
        if running > 0 { return .running }
        return passed > 0 ? .passed : nil
    }

    /// How they stand, how many passed and which failed. A commit with more checks than GitHub listed may have a failed one among the others.
    func say(into said: inout Said) {
        said["checks"] = word.map { .string($0.rawValue) }
        said["passed"] = .number(Double(passed))
        said["failed"] = failed.isEmpty ? nil : .array(failed.map { .string($0.name) })
        guard isCut else { return }
        let why = "GitHub listed only \(all.count) of its checks"
        // None failed as far as it's known, which is something said: a question of it isn't left waiting for what GitHub never lists.
        if failed.isEmpty { said["failed"] = [] }
        said.doubt("passed", why)
        said.doubt("failed", why)
        if word != .failed { said.doubt("checks", why) }
    }

    static let values = [
        LiveValue("checks", .choice(ChecksWord.allCases.map(\.rawValue)), "how its checks stand; waiting is for somebody's approval to run"),
        LiveValue("passed", .number, "how many checks passed"),
        LiveValue("failed", .list(.text), "the checks that failed"),
    ]
}

/// Values as they are said, one after another, with why for those that aren't known.
struct Said {
    private(set) var values: JSONObject = [:]
    private(set) var partly: [String: String] = [:]

    subscript(name: String) -> JSONValue? {
        get { values[name] }
        set { values[name] = newValue }
    }

    mutating func doubt(_ name: String, _ why: String) { partly[name] = why }

    mutating func date(_ name: String, _ date: Date?) { values[name] = date.map { .string($0.ISO8601Format()) } }

    mutating func text(_ name: String, _ text: String?) { values[name] = text.flatMap { $0.isEmpty ? nil : .string($0) } }

    mutating func texts(_ name: String, _ texts: [String]) { values[name] = texts.isEmpty ? nil : .array(texts.map(JSONValue.string)) }

    /// Whose turn, why and since when; or that it isn't known whose account this is.
    mutating func turn(_ turn: Turn?) {
        guard let turn else { return ["turn", "reason", "since"].forEach { doubt($0, "Whose GitHub account this is isn’t known") } }
        values["turn"] = .string(turn.whose.rawValue)
        values["reason"] = .string(turn.reason.rawValue)
        date("since", turn.since)
    }

    var reading: LiveReading { LiveReading(values, partly: partly) }
}

extension Known {
    /// Why nothing is known of it; nil where something is. One GitHub no longer has, or this account can't see, is none that's known.
    var unsaid: String? {
        switch self {
        case .facts: nil
        case .waiting: "GitHub hasn’t answered"
        case .trouble(.notFound, _): "Not found, or no access"
        case .trouble(let trouble, last: nil): GitHubTrouble.words(trouble)
        case .trouble: nil
        }
    }

    /// The facts it's read by: none where `unsaid` says why.
    var said: Facts? { unsaid == nil ? facts : nil }

    /// When what's known was so, where it isn't known to be so still.
    var asOf: Date? { if case .facts(_, let asOf) = self { asOf } else { nil } }
}

extension GitHubTrouble {
    static func words(_ trouble: GitHubTrouble) -> String {
        switch trouble {
        case .notInstalled: "GitHub CLI isn’t installed"
        case .signedOut: "Not signed in to GitHub"
        case .offline: "Offline"
        case .notFound: "Not found, or no access"
        case .limited: "GitHub’s limit is used up"
        case .tooMuch, .server: "GitHub didn’t answer"
        case .cancelled: "GitHub hasn’t answered"
        }
    }
}

// MARK: A pull request

extension PullFacts {
    static let turnValues = [
        LiveValue("turn", .choice(["yours", "theirs", "done"]), "whose turn it is, for the person whose Mac this is"),
        LiveValue("reason", .choice(Turn.Reason.allCases.map(\.rawValue)), "why it's their turn"),
        LiveValue("since", .date, "since when"),
    ]

    /// What GitHub says of a pull request, beside its title (`headline`, which its card keeps too).
    static let values: [LiveValue] = [
        LiveValue("repository", .text, "owner/name"), LiveValue("number", .number, "its number there"), LiveValue("author", .text, "who opened it"),
        LiveValue("state", .choice(["open", "merged", "closed"]), "where it is; a draft is open"), LiveValue("draft", .yesNo, "whether it's a draft"),
    ] + turnValues + Checks.values + [
        LiveValue("decision", .choice(["approved", "changesRequested", "reviewRequired"]), "what its reviews come to, where the repository asks for them"),
        LiveValue("reviews", .records([
            LiveValue("by", .text, "who"), LiveValue("says", .choice(["approved", "changesRequested", "commented", "dismissed"]), "what they said last"), LiveValue("at", .date, "when"),
        ]), "each person's last review"),
        LiveValue("waitingOn", .list(.text), "who was asked to review it and hasn't"),
        LiveValue("conflicts", .yesNo, "whether it conflicts with the branch it goes into"),
        LiveValue("additions", .number, "lines added"), LiveValue("deletions", .number, "lines removed"), LiveValue("comments", .number, "how many comments it has"),
        LiveValue("branch", .text, "its branch"), LiveValue("base", .text, "the branch it goes into"),
        LiveValue("createdAt", .date, "when it was opened"), LiveValue("pushedAt", .date, "when its last commit came"), LiveValue("mergedAt", .date, "when it was merged"),
        LiveValue("closedAt", .date, "when it was closed without being merged"), LiveValue("mergedBy", .text, "who merged it"),
        LiveValue("asOf", .date, "when this was so, where GitHub hasn't said since"),
    ]
}

extension GitHubKnowledge {
    /// What's said of a pull request, on a card or on none. `stack` is the one it's read in, where that's known.
    func said(of name: PullName, in stack: StackFacts?) -> LiveReading {
        let known = answer(name)
        var said = Said()
        // Its name says these.
        said.text("repository", name.repo.text)
        said["number"] = .number(Double(name.number))
        guard let pull = known.said else { return LiveReading(said.values, missing: known.unsaid) }
        let isOpen = pull.state == .open
        said.text("repository", pull.name.repo.text)
        said["number"] = .number(Double(pull.name.number))
        said.text("headline", pull.title)
        said.text("author", pull.author.login)
        said.text("state", pull.state.rawValue)
        said["draft"] = .bool(isOpen && pull.isDraft)
        said.turn(turn(of: pull, named: name, in: stack))
        pull.checks.say(into: &said)
        said.text("decision", pull.decision?.rawValue)
        said["reviews"] = pull.reviews.isEmpty ? nil : .array(pull.reviews.map { review in
            ["by": .string(review.by.login), "says": .string(review.says.rawValue), "at": .string(review.at.ISO8601Format())]
        })
        said.texts("waitingOn", isOpen ? pull.asked.compactMap(\.of.waitedOn) : [])
        said["conflicts"] = .bool(isOpen && pull.hasConflicts)
        if isOpen, !pull.hasConflicts, pull.mergeable == .unknown { said.doubt("conflicts", "GitHub is still working out whether it merges") }
        said["additions"] = .number(Double(pull.additions))
        said["deletions"] = .number(Double(pull.deletions))
        said["comments"] = .number(Double(pull.comments))
        said.text("branch", pull.headBranch)
        said.text("base", pull.base)
        said.date("createdAt", pull.createdAt)
        said.date("pushedAt", pull.headAt)
        said.date("mergedAt", pull.mergedAt)
        said.date("closedAt", pull.state == .closed ? pull.closedAt : nil)
        said.text("mergedBy", pull.mergedBy)
        said.date("asOf", known.asOf)
        return said.reading
    }
}
