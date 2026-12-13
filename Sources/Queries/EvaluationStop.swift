import Canvas
import QueryLanguage

/// Why an evaluation stopped before it had an answer: it was refused (the refusal is the query's
/// answer), or it needs what only the main actor can say, which it noted and its driver asks for
/// before it runs again from the start (`Evaluation.drive`, `driveNow`).
enum EvaluationStop: Error {
    case refused(QueryError)
    case needsMain

    static var cancelled: EvaluationStop { .refused(.cancelledQuery) }
}

/// What the evaluation asked the main actor for, the shapes in the order asked, and what of them
/// is left to ask.
struct MainAsk: Sendable {
    enum Kind: Sendable {
        /// The derived names of shapes.
        case names
        /// A word's verdict on shapes.
        case verdicts(word: String)
        /// What the words say is the matter with shapes.
        case problems(words: [String])
    }

    let kind: Kind
    var rest: ArraySlice<ShapeID>

    init(_ kind: Kind, of ids: [ShapeID]) {
        self.kind = kind
        rest = ids[...]
    }
}

/// What the main actor answered of the first shapes of an ask: the answers, and how many shapes of
/// the ask they were.
enum MainSlice: Sendable {
    case names([ShapeID: String?], done: Int)
    case verdicts([ShapeID: Bool], done: Int)
    case problems([ShapeID: [ShapeProblem]], done: Int)

    var done: Int {
        switch self {
        case .names(_, let done), .verdicts(_, let done), .problems(_, let done): done
        }
    }
}

extension MainFacts {
    /// As many of the shapes `ask` has left as a slice holds, from the first.
    func answer(_ ask: MainAsk) throws(QueryError) -> MainSlice {
        switch ask.kind {
        case .names:
            let asked = try titles(of: ask.rest)
            return .names(asked.answers, done: asked.done)
        case .verdicts(let word):
            let asked = try verdicts(word, of: ask.rest)
            return .verdicts(asked.answers, done: asked.done)
        case .problems(let words):
            let asked = try problems(words, of: ask.rest)
            return .problems(asked.answers, done: asked.done)
        }
    }
}
