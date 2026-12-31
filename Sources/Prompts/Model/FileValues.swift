import Canvas
import Foundation

// What the file keeps outside undo: the answers prompts got, by the turn they answer, and the lines pulls last came to, by the page and the pull.
// Both are kept when their shape is deleted, so what undo brings back has what it had; what no shape of the file has any more is dropped as the
// file is next opened (`PromptBoard`). A copy of a prompt in the file has its turns, and so their answers; one in another file has none.

/// The file's kept answers: no step holds one, so Undo never takes back a run.
public enum PromptAnswersProperty: FileProperty {
    public static let key: PropertyKey = "prompt-answers"
    public static var defaultValue: KeptAnswers { KeptAnswers() }
    public static var isUndone: Bool { false }
}

/// The lines its pulls last came to: worked out, so none of a step.
public enum PulledLinesProperty: FileProperty {
    public static let key: PropertyKey = "pulled-lines"
    public static var defaultValue: KeptPulls { KeptPulls() }
    public static var isUndone: Bool { false }
}

extension CanvasEditor {
    /// Writes values no step holds, as the app does by itself, in the middle of typing too: a commit of its own there would end the step of what's
    /// being typed, and what's typed after it would be another to undo.
    func keepByItself(_ body: (inout Transaction) -> Void) {
        func write() { byItself { transact { body(&$0) } } }
        if editingShapeID == nil || !undoHistory.joiningNewest(write) { write() }
    }
}

extension Transaction {
    /// Writes what a turn was answered, in place of what was kept of it, with the texts it was sent and read by their ids (`KeptAnswers.id(of:)`).
    /// `asked` is every turn of its card, and what a card's answers keep has a limit (`KeptAnswers.mostKept`).
    public mutating func keep(_ answers: [PromptAnswer], saying texts: [String: String] = [:], to turn: PartID, of asked: [PartID]) {
        var kept = fileValue(PromptAnswersProperty.self)
        kept[turn] = answers
        kept.texts.merge(texts) { was, _ in was }
        kept.trim(asked)
        setFileValue(PromptAnswersProperty.self, to: kept)
    }

    /// Writes the lines each of a page's pulls came to, by its id: a pull not named keeps what it had.
    public mutating func keep(_ lines: [String: [PulledLine]], of page: ShapeID) {
        var kept = fileValue(PulledLinesProperty.self)
        for (pull, lines) in lines.sorted(by: { $0.key < $1.key }) { kept[pull, on: page] = lines }
        setFileValue(PulledLinesProperty.self, to: kept)
    }

    /// Drops what's kept of shapes the file no longer has, and of pulls a page's text no longer has.
    mutating func dropLeftOver(in file: CanvasFile) {
        var answers = fileValue(PromptAnswersProperty.self), pulls = fileValue(PulledLinesProperty.self)
        answers.keep(only: Set(file.everyBoard.flatMap { file[$0].shapes }.flatMap { $0.typed(as: PromptCard.self)?.props.everyTurn.map(\.id) ?? [] }))
        var markers: [ShapeID: Set<String>] = [:]
        pulls.pulls.removeAll { pull in
            if markers[pull.page] == nil {
                markers[pull.page] = Set(PullMarker.all(in: file.record(pull.page)?.typed(as: SkillFile.self)?.props.text ?? "").map(\.id))
            }
            return markers[pull.page]?.contains(pull.id) != true
        }
        setFileValue(PromptAnswersProperty.self, to: answers)
        setFileValue(PulledLinesProperty.self, to: pulls)
    }
}

extension CanvasFile {
    /// The answers a turn got, as they came: one for each run it made; none for one that never came back with any.
    public func answers(to turn: PartID) -> [PromptAnswer] { self[PromptAnswersProperty.self][turn] }

    /// The same as they read now, the person's words over those they changed.
    public func answers(to turn: PromptTurn) -> [PromptAnswer] { self[PromptAnswersProperty.self][turn] }

    /// What a prompt says to whatever names it; nil while there is nothing.
    public func latestAnswer(of prompt: ShapeID) -> PromptAnswer? {
        record(prompt)?.typed(as: PromptCard.self).flatMap { self[PromptAnswersProperty.self].latest(of: $0.props) }
    }
}

/// The answers a file's prompts got (`prompt-answers`), by the turn they answer, and each text they were sent or read once, however many turns
/// were sent it.
public struct KeptAnswers: SchemaDefined, Equatable {
    public static let properties = Properties<KeptAnswers> {
        Property("turns", \.turns)
        Property("texts", \.texts)
    }
    /// By the turn's id, as a string.
    private(set) var turns: [String: [PromptAnswer]]
    /// By their ids (`id(of:)`).
    public internal(set) var texts: [String: String]

    public init() { (turns, texts) = ([:], [:]) }

    /// What a turn was answered, as it came; setting none forgets it.
    public subscript(turn: PartID) -> [PromptAnswer] {
        get { turns[turn.description] ?? [] }
        set { turns[turn.description] = newValue.isEmpty ? nil : newValue }
    }

    /// What a turn's answers say now: those the person wrote over in their words, and finished, however they ended. All that reads an answer reads
    /// it here, and what keeps one goes by the turn's id, so an edit is never kept as what came.
    public subscript(turn: PromptTurn) -> [PromptAnswer] { turn.edited(over: self[turn.id]) }

    public var isEmpty: Bool { turns.isEmpty }

    /// What a text is kept by.
    public static func id(of text: String) -> String { String(FileAsset.hash(of: Data(text.utf8)).prefix(16)) }

    /// A text by its id; nil for one no longer kept.
    public func text(_ id: String?) -> String? { id.flatMap { texts[$0] } }

    /// What a prompt says to whatever names it: of the last turn answered, the first answer that finished, or else one cut off at the limit; where
    /// it only failed or was stopped, the same of the turn before, then of what's Before, and with none there either the last with words.
    public func latest(of prompt: PromptCard) -> PromptAnswer? {
        func answered(_ turns: [PromptTurn]) -> [[PromptAnswer]] { turns.reversed().map { turn in self[turn].filter { !$0.text.isEmpty } } }
        func good(_ turns: [[PromptAnswer]]) -> PromptAnswer? { turns.lazy.compactMap { $0.first { $0.outcome == .finished } ?? $0.first(where: \.isGood) }.first }
        let now = answered(prompt.turns)
        return good(now) ?? good(answered(prompt.before?.turns ?? [])) ?? now.lazy.compactMap(\.first).first
    }

    /// The turns whose answers aren't the other's.
    func changed(from other: KeptAnswers) -> Set<PartID> {
        Set(Set(turns.keys).union(other.turns.keys).filter { turns[$0] != other.turns[$0] }.compactMap { UUID(uuidString: $0).map { PartID($0) } })
    }

    /// Drops the answers of every other turn, and the texts none is left to name.
    mutating func keep(only kept: Set<PartID>) {
        let names = Set(kept.map(\.description))
        turns = turns.filter { names.contains($0.key) }
        let named = Set(turns.values.joined().flatMap(\.texts))
        texts = texts.filter { named.contains($0.key) }
    }

    /// About the most of a prompt's answers a file keeps: past it the files its oldest turns read go first, but for those a later one read too.
    static let mostKept = 1_000_000

    mutating func trim(_ asked: [PartID]) {
        func size() -> Int {
            asked.reduce(0) { $0 + self[$1].reduce(0) { $0 + $1.text.utf8.count } }
                + Set(asked.flatMap { self[$0] }.flatMap(\.texts)).reduce(0) { $0 + (texts[$1]?.utf8.count ?? 0) }
        }
        guard size() > Self.mostKept else { return }
        for turn in asked {
            var answers = self[turn]
            for index in answers.indices {
                for read in answers[index].read.indices { (answers[index].read[read].text, answers[index].read[read].listing) = (nil, nil) }
                for read in answers[index].carried.indices { answers[index].carried[read].text = nil }
            }
            self[turn] = answers
            if size() <= Self.mostKept { break }
        }
        let named = Set(turns.values.joined().flatMap(\.texts))
        texts = texts.filter { named.contains($0.key) }
    }
}

/// What one run came back with.
public struct PromptAnswer: SchemaDefined, Equatable {
    public static let properties = Properties<PromptAnswer> {
        Property("text", \.text)
        Property("outcome", \.outcome)
        Property("reason", \.reason)
        Property("model", \.model)
        Property("effort", \.effort)
        Property("filled", \.filled)
        Property("from", \.from)
        Property("message", \.message)
        Property("read", \.read)
        Property("carried", \.carried)
        Property("passed", \.passed)
        Property("went", \.went)
        Property("seconds", \.seconds)
        Property("at", \.at).required()
    }
    /// The answer, or as much of it as came.
    public var text: String
    public var outcome: AnswerOutcome
    /// Why it stopped short, in the words the card says; empty for one that finished.
    public var reason: String
    public var model: String
    public var effort: String
    /// What each blank held for this run, by the blank's name, those of the turns before it among them.
    public var filled: [String: PromptValue]
    /// Which of the turn before's answers it goes on from, by its place.
    public var from: Int
    /// The turn's words as they were sent, by their id among the file's texts.
    public var message: String
    /// The skill it was given and the files it asked for, in order.
    public var read: [FileRead]
    /// The files read for the turns before it, as they went with it again.
    public var carried: [FileRead]
    /// Its thread wasn't asked this turn, as another was replied to alone: it has no words, and goes on from the one it names.
    public var passed: Bool
    /// Those of the answers before it that went with it in the person's words, by their turns' ids: each by its text's (`KeptAnswers.id(of:)`).
    public var went: [String: String]
    public var seconds: Double
    /// When it ended.
    public var at: Date

    public init(text: String = "", outcome: AnswerOutcome = .finished, reason: String = "", model: String = "", effort: String = "",
                filled: [String: PromptValue] = [:], from: Int = 0, message: String = "", read: [FileRead] = [], carried: [FileRead] = [],
                passed: Bool = false, went: [String: String] = [:], seconds: Double = 0, at: Date) {
        self.text = text
        self.outcome = outcome
        self.reason = reason
        self.model = model
        self.effort = effort
        self.filled = filled
        self.from = from
        self.message = message
        self.read = read
        self.carried = carried
        self.passed = passed
        self.went = went
        self.seconds = seconds
        self.at = at
    }
    public init() { self.init(at: Date(timeIntervalSinceReferenceDate: 0)) }

    /// Whether it ended by itself with something to read: one that failed or was stopped never takes its place.
    var isGood: Bool { outcome == .finished || outcome == .cutOff }

    /// The texts it names, by their ids.
    var texts: [String] { (message.isEmpty ? [] : [message]) + (read + carried).flatMap { [$0.text, $0.listing].compactMap(\.self) } }
}

extension PromptAnswer: ShapeNaming {}
extension KeptAnswers: ShapeNaming {}

/// How a run ended.
public enum AnswerOutcome: String, CaseIterable, Codable, Sendable {
    case finished, stopped, cutOff, declined, failed
}

extension AnswerOutcome: SchemaCases {
    public var schemaTitle: String {
        switch self {
        case .finished: "Finished"
        case .stopped: "Stopped"
        case .cutOff: "Cut Off"
        case .declined: "Declined"
        case .failed: "Failed"
        }
    }
}

/// A file a run was given or asked for, and whether it got it.
public struct FileRead: SchemaDefined, Hashable {
    public static let properties = Properties<FileRead> {
        Property("path", \.path).required()
        Property("file", \.file)
        Property("skill", \.skill)
        Property("wasGiven", \.wasGiven)
        Property("tokens", \.tokens)
        Property("text", \.text)
        Property("listing", \.listing)
        Property("hidden", \.hidden)
        Property("forced", \.forced)
        Property("home", \.home)
    }
    public var path: String
    /// The file it was, to light it and go to it; nil for one that isn't there.
    public var file: ShapeID?
    /// What the skill is called whose `SKILL.md` this is; nil for a file that was read.
    public var skill: String?
    /// False for a script, or a file that isn't there: the model was told no. Of a skill, false for one that was offered and not loaded, whose
    /// words are then its line of the list.
    public var wasGiven: Bool
    /// About how many it added to what was sent.
    public var tokens: Int
    /// The words it was given, as they were then, by their id among the file's texts; nil where it was given none, or they're no longer kept.
    public var text: String?
    /// The line a skill was offered by, its name and description, by its id among the file's texts: what says it was offered in other words once
    /// that line changes, whether or not it was loaded.
    public var listing: String?
    /// A skill that had another's name, so it was never offered.
    public var hidden: Bool
    /// A skill the turn's words named first (`/name`): said as loaded on that turn, whatever was loaded before.
    public var forced: Bool
    /// The skill a file that was read is in: the file goes again only while that skill is joined. Nil for a skill's own row.
    public var home: ShapeID?

    /// Whether it's a skill that was loaded, and not a file or a skill only offered.
    public var isLoaded: Bool { skill != nil && wasGiven }

    public init(path: String, file: ShapeID? = nil, skill: String? = nil, wasGiven: Bool = true, tokens: Int = 0, text: String? = nil,
                listing: String? = nil, isHidden: Bool = false, isForced: Bool = false, home: ShapeID? = nil) {
        self.home = home
        self.forced = isForced
        self.listing = listing
        self.hidden = isHidden
        self.path = path
        self.file = file
        self.skill = skill
        self.wasGiven = wasGiven
        self.tokens = tokens
        self.text = text
    }
    public init() { self.init(path: "") }
}

/// The lines a file's pulls last came to (`pulled-lines`): what a page shows and its folder gets while a formula has a mistake, and before
/// it has been worked out.
public struct KeptPulls: SchemaDefined, Equatable {
    public static let properties = Properties<KeptPulls> { Property("pulls", \.pulls) }
    public var pulls: [KeptPull]

    public init(pulls: [KeptPull]) { self.pulls = pulls }
    public init() { self.init(pulls: []) }

    /// What a page's pull last came to; nil for one that never has, and setting nil forgets it.
    public subscript(pull: String, on page: ShapeID) -> [PulledLine]? {
        get { pulls.first { $0.id == pull && $0.page == page }?.lines }
        set {
            let index = pulls.firstIndex { $0.id == pull && $0.page == page }
            switch (index, newValue) {
            case (let index?, let lines?): pulls[index].lines = lines
            case (let index?, nil): pulls.remove(at: index)
            case (nil, let lines?): pulls.append(KeptPull(page: page, id: pull, lines: lines))
            case (nil, nil): break
            }
        }
    }
}

/// One pull of one page, and its lines.
public struct KeptPull: SchemaDefined, Equatable {
    public static let properties = Properties<KeptPull> {
        Property("page", \.page).required()
        Property("id", \.id).required()
        Property("lines", \.lines)
    }
    public var page: ShapeID
    /// The pull's, as its marker says it.
    public var id: String
    public var lines: [PulledLine]

    public init(page: ShapeID, id: String, lines: [PulledLine] = []) {
        self.page = page
        self.id = id
        self.lines = lines
    }
    public init() { self.init(page: ShapeID(), id: "") }
}

/// A line a formula found on the board, and the card it came from.
public struct PulledLine: SchemaDefined, Hashable {
    public static let properties = Properties<PulledLine> {
        Property("text", \.text).required()
        Property("source", \.source)
    }
    public var text: String
    /// Nil for one of no single card: a count.
    public var source: ShapeID?

    public init(_ text: String, from source: ShapeID? = nil) {
        self.text = text
        self.source = source
    }
    public init() { self.init("") }
}
