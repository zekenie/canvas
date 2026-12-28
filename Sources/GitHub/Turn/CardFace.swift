import Foundation

/// What a card says, worked out from what's known at a moment: words, marks and whether it's bright. Drawing it, saying it to VoiceOver, and
/// writing it in the panel and in the agent's read all go by this one value, so none says what another doesn't. Pure.
public struct CardFace: Equatable, Sendable {
    public enum Tone: String, Sendable {
        /// The person's turn.
        case bright
        /// Somebody else's, or nothing to do.
        case dim
    }
    public var tone: Tone
    /// GitHub's title for a pull request, the heading for a stack; nil for a repository, and for a stack with none.
    public var title: String?
    /// At the title's right end: "2 of 4 merged".
    public var note: String?
    /// The lines under the title, in the order they're drawn. A stack's is one, over its rows.
    public var lines: [Line]
    /// A stack's pull requests, the last to merge first, as they're drawn.
    public var rows: [Row]
    /// The branch a stack goes into, at its foot.
    public var base: String?
    /// What a search found, in GitHub's order: those it listed of the `count` there are.
    public var found: [Found]
    public var count: Int?
    /// At a search's foot, while what it found isn't fresh: "as of 18:10".
    public var foot: String?
    /// Nothing is known yet: bars stand for the lines.
    public var isWaiting: Bool
    /// The agent's line, while what it's about is still so. It takes the last line's place.
    public var says: String?
    /// The commit the card stands at, where it has one.
    public var head: String?

    public init(tone: Tone = .dim, title: String? = nil, note: String? = nil, lines: [Line] = [], rows: [Row] = [], base: String? = nil,
                found: [Found] = [], count: Int? = nil, foot: String? = nil, isWaiting: Bool = false, says: String? = nil, head: String? = nil) {
        self.tone = tone
        self.title = title
        self.note = note
        self.lines = lines
        self.rows = rows
        self.base = base
        self.found = found
        self.count = count
        self.foot = foot
        self.isWaiting = isWaiting
        self.says = says
        self.head = head
    }

    /// What stands before a line. `none` for the ordinary state: waiting on somebody else.
    public enum Mark: String, Codable, Sendable {
        case yourTurn, changes, comment, pushed, failed, conflicts, behind, ready, passed, running, draft, merging, merged, closed, approved
        case branch, release, pulls
        /// An issue: open, closed as done, and closed for another reason.
        case issue, done, notPlanned
        case offline, notInstalled, signedOut, noAccess, limited
    }

    public struct Line: Equatable, Sendable {
        public var mark: Mark?
        public var words: String
        /// At its right end: how long, how many, a size.
        public var trailing: String?
        /// The last line's: who and which, in the quiet ink.
        public var isQuiet: Bool
        /// Comments, beside a bubble; nil where there are none to say.
        public var comments: Int?

        public init(_ mark: Mark? = nil, _ words: String, trailing: String? = nil, isQuiet: Bool = false, comments: Int? = nil) {
            self.mark = mark
            self.words = words
            self.trailing = trailing
            self.isQuiet = isQuiet
            self.comments = comments
        }
    }

    /// A pull request or an issue a search found.
    public struct Found: Equatable, Sendable, Identifiable {
        public var name: FoundName
        public var title: String
        /// How it stands, and in words with what it is: "draft pull request".
        public var mark: Mark
        public var words: String
        public var id: FoundName { name }

        public init(name: FoundName, title: String, mark: Mark, words: String) {
            self.name = name
            self.title = title
            self.mark = mark
            self.words = words
        }

        /// It as a row is drawn.
        public var line: Line { Line(mark, title, trailing: name.short) }
    }

    public struct Row: Equatable, Sendable, Identifiable {
        public enum Place: String, Sendable { case merged, closed, next, open }
        public var name: PullName
        public var title: String
        /// Under its title: "Approved", "Waiting on priya".
        public var words: String
        /// At the right of that: its checks.
        public var checks: Line?
        public var place: Place
        public var id: PullName { name }

        public init(name: PullName, title: String, words: String, checks: Line? = nil, place: Place) {
            self.name = name
            self.title = title
            self.words = words
            self.checks = checks
            self.place = place
        }
    }
}
