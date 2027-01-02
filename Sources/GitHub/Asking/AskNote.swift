import LanguageModels
import QueryTranslation

/// The line under the field's words: what it has to say of them, and what there is to do about it. None of it is in the file.
struct AskNote: Hashable {
    var words: String
    var symbol: String?
    /// At its end, to copy or to type: a command.
    var trailing: String?
    /// A button to Settings, where a model is connected.
    var opensSettings = false

    /// The model's question, which more words answer.
    static func question(_ words: String) -> AskNote { AskNote(words: words, symbol: "questionmark.circle") }

    static let nothing = AskNote(words: "Nothing found")
    /// Asking again is all there is to do.
    static func failed(_ words: String) -> AskNote { AskNote(words: words, symbol: "exclamationmark.circle") }
}

extension AskNote {
    init(_ trouble: GitHubTrouble) {
        switch trouble {
        case .signedOut: self.init(words: "Not signed in to GitHub", symbol: "person.crop.circle", trailing: "gh auth login")
        case .notInstalled: self.init(words: "GitHub CLI isn't installed", symbol: "terminal", trailing: "brew install gh")
        case .offline: self.init(words: "Offline", symbol: "wifi.slash")
        case .limited: self.init(words: "Out of requests to GitHub", symbol: "hourglass")
        case .tooMuch, .server, .cancelled, .notFound: self = .failed("GitHub didn't answer")
        }
    }

    init(_ error: LanguageModelError) {
        switch error {
        case .noKey, .notSignedIn: self.init(words: InterpretationWords.noKey, symbol: "key", opensSettings: true)
        case .unauthorized: self.init(words: InterpretationWords.keyRejected, symbol: "key", opensSettings: true)
        default: self = .failed(error.message)
        }
    }

    /// No model here to ask.
    static let unavailable = failed(InterpretationWords.unavailable)
    static let unusable = failed(InterpretationWords.unusable)
}
