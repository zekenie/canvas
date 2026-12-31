import Canvas
import CoreGraphics

/// Running a prompt and keeping its answers: how long things wait, and what the menus say.
@MainActor
enum AnswerStyle {
    /// The most tokens a run may answer with, over its turns one at a time.
    static let maxTokens = 16_000
    /// How long a turn of the card takes, how often it moves, and how narrow it gets half way round, of its width.
    static let turn = Duration.milliseconds(200)
    static let turnFrame = Duration.milliseconds(16)
    static let turnEdge: CGFloat = 0.02
    /// How long words that come wait, to be drawn together.
    static let wordsWait = Duration.milliseconds(50)
    static let tick = Duration.seconds(1)
    /// Ticks between writings of what has come.
    static let ticksToKeep = 3

    static let keepAsNote = "Keep as Note", keepThreadAsNote = "Keep Thread as Note", copyAnswer = "Copy Answer"
    static let keepCaption = "Keep as note", addToNote = "Add to note", useInPrompt = "Use in prompt"
    static func addTo(_ page: String) -> String { "Add to \(page)" }
    static let keepThreadCaption = "Keep thread as note", addThreadToNote = "Add thread to note"
    static func addThreadTo(_ page: String) -> String { "Add thread to \(page)" }
}
