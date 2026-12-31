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
    /// The words are the person's, over what came (`PromptTurn.edited`).
    public var isEdited = false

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
    /// Whether it failed and nothing was made of it: one the person wrote over is as they want it.
    var isFailed: Bool { phase == .ended(.failed) && !isEdited }
    /// Whether it's all there: it finished, or it's as the person made it, however it ended.
    var isWhole: Bool { phase == .ended(.finished) || isOver && isEdited }

    /// One that's kept.
    init(_ answer: PromptAnswer) {
        self.init(.ended(answer.outcome), model: answer.model, effort: answer.effort, filled: answer.filled, from: answer.from, text: answer.text, read: answer.read,
                  reason: answer.reason, seconds: answer.seconds, isPassed: answer.passed)
    }
}

extension EditedAnswer {
    /// Nothing but white space, which is no answer: what came stands while there's only that.
    var isBlank: Bool { text.allSatisfy(\.isWhitespace) }
}

extension PromptTurn {
    /// What one of its answers says in the person's words; nil where it says what came.
    func edit(of run: Int) -> String? { edited.first { $0.run == run && !$0.isBlank }?.text }

    /// How many answers the person's words are over, where the file has none of what came: pasted there, theirs are all there is. A board made by
    /// hand holds any number.
    var editedRuns: Int { edited.map(\.run).filter { (0..<100).contains($0) }.reduce(-1, max) + 1 }

    /// Its answers with the person's words over those they wrote over.
    func edited(over answers: [PromptAnswer]) -> [PromptAnswer] {
        guard !edited.isEmpty else { return answers }
        return (answers.isEmpty ? Array(repeating: PromptAnswer(), count: editedRuns) : answers).enumerated().map { run, answer in
            guard let text = edit(of: run) else { return answer }
            var answer = answer
            (answer.text, answer.outcome) = (text, .finished)
            return answer
        }
    }

    /// The same of runs as they're shown: one still coming says what comes.
    func edited(over runs: [PromptRun]) -> [PromptRun] {
        guard !edited.isEmpty else { return runs }
        return (runs.isEmpty ? Array(repeating: PromptRun(.ended(.finished)), count: editedRuns) : runs).enumerated().map { place, run in
            guard run.isOver, let text = edit(of: place) else { return run }
            var run = run
            (run.text, run.isEdited) = (text, true)
            return run
        }
    }

    /// Has one of its answers say `text`, where `came` is what came for it: put back to that, it's no edit.
    mutating func edit(_ run: Int, to text: String?, over came: String?) {
        edited.removeAll { $0.run == run }
        guard let text, came.map({ $0.utf8.elementsEqual(text.utf8) }) != true else { return }
        edited.append(EditedAnswer(run: run, text: text))
        edited.sort { $0.run < $1.run }
    }
}

/// One of a prompt's answers: of which turn, and by its place which of that turn's runs.
struct AnswerPlace: Hashable, Sendable {
    let prompt: ShapeID
    let turn: PartID
    let run: Int
}

extension Transaction {
    /// Has an answer say `text`, over what came for it (`CanvasEditor.came`): nil puts that back.
    mutating func write(_ text: String?, as answer: AnswerPlace, over came: String?) {
        update(inFile: answer.prompt) { $0.modify(as: PromptCard.self) { $0.props.change(answer.turn) { $0.edit(answer.run, to: text, over: came) } } }
    }
}

extension CanvasEditor {
    private func asked(_ turn: PartID, on prompt: ShapeID) -> PromptTurn? {
        shape(inFile: prompt)?.typed(as: PromptCard.self)?.props.everyTurn.first { $0.id == turn }
    }

    /// An answer's words as they're typed in: the person's, though there's nothing in them, else what came so far; nil once its turn has gone,
    /// whose answers the file may keep.
    func typedWords(of answer: AnswerPlace) -> String? {
        guard let turn = asked(answer.turn, on: answer.prompt) else { return nil }
        let runs = promptRuns(of: answer.turn, on: answer.prompt)
        guard runs.indices.contains(answer.run) else { return nil }
        let run = runs[answer.run]
        return run.isOver ? turn.edited.first { $0.run == answer.run }?.text ?? run.text : run.text
    }

    /// What came for an answer, whatever the person made of it; nil where nothing did, or in a file that has none of it.
    func came(for answer: AnswerPlace) -> String? {
        let came = promptBoard?.runs(of: answer.prompt).flatMap { $0.turn == answer.turn ? $0.runs.map(\.text) : nil } ?? file.answers(to: answer.turn).map(\.text)
        return came.indices.contains(answer.run) && !came[answer.run].isEmpty ? came[answer.run] : nil
    }

    /// Whether it can be typed in: it has all come, and its card can be written.
    func canType(in answer: AnswerPlace) -> Bool {
        let runs = promptRuns(of: answer.turn, on: answer.prompt)
        return !isReadOnly(inFile: answer.prompt) && asked(answer.turn, on: answer.prompt) != nil && runs.indices.contains(answer.run) && runs[answer.run].isOver
    }

    /// Whether the person wrote over it, with what came there to be put back.
    func canRevert(_ answer: AnswerPlace) -> Bool { came(for: answer) != nil && asked(answer.turn, on: answer.prompt)?.edit(of: answer.run) != nil }

    /// A turn's runs as they are now, the person's words over what came: those under way (`live`, else as the board says them), or what's kept.
    func promptRuns(of turn: PartID, on prompt: ShapeID, live: [PromptRun]? = nil) -> [PromptRun] {
        let runs = live ?? promptBoard?.runs(of: prompt).flatMap { $0.turn == turn ? $0.runs : nil } ?? file.answers(to: turn).map(PromptRun.init)
        return asked(turn, on: prompt)?.edited(over: runs) ?? runs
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
        let outcomes = kept[last].filter { !$0.passed }.map(\.outcome)
        self = outcomes.allSatisfy { $0 == .finished } && !outcomes.isEmpty ? .finished : outcomes.allSatisfy { $0 == .finished || $0 == .stopped } ? .stopped : .failed
    }
}
