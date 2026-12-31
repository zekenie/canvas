/// A page's pulled lines as its folder has them, changed there: what the page shows in the pull's place until it's chosen what becomes of them.
public struct PullChange: Hashable, Sendable {
    /// The pull's id.
    public var pull: String
    public var lines: [String]
    /// Which of them are changed, by their index.
    public var changed: Set<Int>

    public init(_ pull: String, lines: [String], changed: Set<Int>) {
        self.pull = pull
        self.lines = lines
        self.changed = changed
    }
}

/// Something a card says of itself besides what it holds, and what can be done about it: where a skill is saved, which of two texts to keep, why a
/// prompt can't run. Whoever knows it says it on the `PromptBoard`; whoever draws the shape draws it, its choices as buttons.
public struct CardNotice: Hashable, Sendable {
    public enum Tone: Hashable, Sendable {
        case quiet, amber, red
    }

    /// A button beside the words, by what it does.
    public struct Choice: Hashable, Sendable, Identifiable {
        public let id: String
        public let title: String

        public init(_ id: String, _ title: String) {
            self.id = id
            self.title = title
        }
    }

    /// The choice that opens Settings, to sign in.
    public static let settings = "settings"
    /// Said of a prompt nobody is signed in to run: its foot says it, with Settings where Run stands.
    public var isSignedOut: Bool { tone == .red && choices.map(\.id) == [Self.settings] }

    public var words: String
    /// A name said after the words, in the letters code has: "This project already has a `commit-message`".
    public var code: String?
    /// The folder a skill is saved in, first, with the words at the far side: `~/.claude/skills/commit`, "hides this project's".
    public var path: String?
    public var tone: Tone
    public var choices: [Choice]
    /// The pull of a page it's about, whose lines it's drawn under; nil for the whole card.
    public var pull: PullChange?

    public init(_ words: String, code: String? = nil, path: String? = nil, tone: Tone = .quiet, choices: [Choice] = [], pull: PullChange? = nil) {
        self.words = words
        self.code = code
        self.path = path
        self.tone = tone
        self.choices = choices
        self.pull = pull
    }
}
