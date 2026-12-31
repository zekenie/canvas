import Canvas
import Foundation

/// One run under way, or just over: how far it is, and what has come.
public struct PromptRun: Hashable, Sendable {
    public enum Phase: Hashable, Sendable {
        /// Waiting its turn, with so many runs before it.
        case inLine(Int)
        /// Sent, with no word yet.
        case thinking(since: Date)
        case writing
        /// Claude is busy: it's asked again then.
        case busy(until: Date)
        case ended(AnswerOutcome)
    }

    public var phase: Phase
    public var model: String
    public var effort: String
    /// What each blank holds for this one, by the blank's name.
    public var filled: [String: PromptValue]
    /// Which of the turn before's answers it goes on from, by its place.
    public var from: Int
    /// As much of the answer as has come.
    public var text: String
    /// The files it asked for so far, in order.
    public var read: [FileRead]
    /// Once it's over: why it stopped short, in the words the card says, and how long it took.
    public var reason: String
    public var seconds: Double
    /// Its thread wasn't asked this turn (`PromptAnswer.passed`).
    public var isPassed: Bool

    public init(_ phase: Phase, model: String = "", effort: String = "", filled: [String: PromptValue] = [:], from: Int = 0, text: String = "", read: [FileRead] = [],
                reason: String = "", seconds: Double = 0, isPassed: Bool = false) {
        self.phase = phase
        self.model = model
        self.effort = effort
        self.from = from
        self.filled = filled
        self.text = text
        self.read = read
        self.reason = reason
        self.seconds = seconds
        self.isPassed = isPassed
    }

    public var isOver: Bool { if case .ended = phase { true } else { false } }

    /// One that's kept.
    init(_ answer: PromptAnswer) {
        self.init(.ended(answer.outcome), model: answer.model, effort: answer.effort, filled: answer.filled, from: answer.from, text: answer.text, read: answer.read,
                  reason: answer.reason, seconds: answer.seconds, isPassed: answer.passed)
    }
}

/// The runs under way of a prompt, or just over: those of one of its turns.
public struct TurnRuns: Hashable, Sendable {
    public var turn: PartID
    public var runs: [PromptRun]

    public init(_ turn: PartID, _ runs: [PromptRun]) {
        self.turn = turn
        self.runs = runs
    }
}

/// How a prompt stands, in a word: what its card, its row in the sidebar and VoiceOver say.
public enum PromptStanding: String, Hashable, Sendable {
    case notRun, running, finished, stopped, failed

    /// `live` are the runs said on the board, `kept` the answers the file has. A run under way of either side of the talk is the prompt's. Of several,
    /// one that failed is said before one that was stopped. A run of a turn that was taken back goes on, and is none of its card's.
    init(of prompt: PromptCard, live: TurnRuns?, kept: KeptAnswers) {
        guard let last = prompt.turns.last else {
            self = .notRun
            return
        }
        if let live, live.runs.contains(where: { !$0.isOver }), prompt.everyTurn.contains(where: { $0.id == live.turn }) {
            self = .running
            return
        }
        let outcomes = kept[last.id].filter { !$0.passed }.map(\.outcome)
        self = outcomes.allSatisfy { $0 == .finished } && !outcomes.isEmpty ? .finished : outcomes.allSatisfy { $0 == .finished || $0 == .stopped } ? .stopped : .failed
    }
}
