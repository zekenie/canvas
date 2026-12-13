import LanguageModels
import QueryTranslation

/// Why words weren't made into a formula, and what a person is told of it: the app's own words for a model's failures
/// (`InterpretationStatus`), and a line for words no formula says.
public enum FormulaWordsProblem: Error, Equatable, Sendable {
    /// No model, no prompt or nothing that works formulas out in this app.
    case unavailable
    /// The model failed: not signed in, a key refused, a limit, no connection, a wait too long.
    case model(LanguageModelError)
    /// The model declined to answer.
    case declined
    /// The words ask for nothing a formula can be, and why (empty when the model doesn't say).
    case cannot(String)
    /// The answer is no formula: cut off, or nothing.
    case unusable
    /// The task asking was cancelled, or the file closed.
    case cancelled

    /// What a person reads in the line the question was asked in; nil for a question taken back, which says nothing.
    public var words: String? {
        switch self {
        case .cancelled: nil
        case .unavailable: InterpretationWords.unavailable
        case .model(let error): InterpretationStatus(.model(error, timedOut: false))?.words
        case .declined, .cannot: Self.noFormula
        case .unusable: InterpretationWords.unusable
        }
    }

    /// What a person can do about it: Settings where a sign-in is missing or refused, else ask again; nothing for words no formula
    /// says, and nothing where there is nothing to ask with.
    public var action: InterpretationStatus.Action? {
        switch self {
        case .cancelled, .unavailable, .cannot: nil
        case .model(let error): InterpretationStatus(.model(error, timedOut: false))?.action
        case .declined, .unusable: .retry
        }
    }

    public static let noFormula = "No formula for these words"
}
