import Foundation

// An answer asked for as it is written (`LanguageModel.stream`): what the model may read while it
// writes it (`ModelFiles`, the one tool there is), and what happens meanwhile (`ModelEvent`). A tool
// is data here, not a closure: Claude Code can't call into the app, so both ways of signing in serve
// the same snapshot, the API key's through a tool of the request's and Claude Code's from a folder
// holding only these files.

/// The files a model may read while it answers, as they were when the request was made. Nothing
/// else is within its reach: they are looked up by path among these, and nothing is opened by name.
public struct ModelFiles: Equatable, Sendable {
    public struct File: Equatable, Sendable {
        public enum Content: Equatable, Sendable {
            /// What reading it gives.
            case text(String)
            /// It is there, but not given, and these words say why ("Scripts don’t run here").
            case refused(String)
        }

        /// Where it is among the others, as they name one another: `examples.md`,
        /// `reference/style.md`. Relative, with no `..` and no hidden part (`.claude/settings.json`,
        /// which a program run among them could take for its own settings); one that isn't is never
        /// found.
        public var path: String
        public var content: Content

        public init(_ path: String, text: String) {
            self.path = path
            content = .text(text)
        }

        public init(_ path: String, refused why: String) {
            self.path = path
            content = .refused(why)
        }
    }

    public var files: [File]
    /// The most reads a run makes, those of a file that isn't there or isn't given among them: past
    /// it, the model is told there are no more, and finishes with what it has.
    public var maxReads: Int
    /// What the tool says of itself, where the request says one (the API key's way; Claude Code's
    /// reading tool is its own).
    public var about: String

    public init(_ files: [File], maxReads: Int = 20, about: String = "Read a file, by its path.") {
        self.files = files
        self.maxReads = maxReads
        self.about = about
    }

    /// `path` as files are looked up by: no leading `./`, no empty or `.` parts; nil for one that
    /// names nothing among them (absolute, or with a `..` or another part that begins with a dot).
    public static func normalized(_ path: String) -> String? {
        let path = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.hasPrefix("/") else { return nil }
        let parts = path.split(separator: "/").filter { $0 != "." }
        guard !parts.isEmpty, !parts.contains(where: { $0.hasPrefix(".") }) else { return nil }
        return parts.joined(separator: "/")
    }

    /// The file a read of `path` means, ignoring case where no name fits exactly (as the Mac's disk
    /// does).
    func file(_ path: String) -> File? {
        guard let path = Self.normalized(path) else { return nil }
        let named = files.compactMap { file in Self.normalized(file.path).map { (path: $0, file: file) } }
        return (named.first { $0.path == path } ?? named.first { $0.path.caseInsensitiveCompare(path) == .orderedSame })?.file
    }
}

/// What came of a model asking to read a file.
public enum ModelRead: Equatable, Sendable {
    case sent
    /// There is no such file.
    case missing
    /// The file isn't given, and why.
    case refused(String)
    /// The run had read as many as it may.
    case overLimit
}

/// What happens while an answer is written.
public enum ModelEvent: Equatable, Sendable {
    /// The service is busy, for this reason, and is asked again by itself in this many seconds.
    case waiting(LanguageModelError, seconds: TimeInterval)
    /// The model is thinking before it writes more.
    case thinking
    /// The next words of the answer. All of them, joined as they came, are `ModelResponse.text`: a
    /// blank line is among them between what was written before a file was read and what follows.
    case text(String)
    /// The model asked for a file, by the path it gave.
    case read(path: String, ModelRead)
    /// The tokens the run has used so far, its turns together; the last one said stands.
    case usage(input: Int, output: Int)
}

/// The answer as it grows, and the words to say for each piece of it: a blank line before the first
/// piece that follows a file read.
struct StreamedAnswer {
    private(set) var text = ""
    private var paused = false

    /// Adds `delta`, and returns what to say of it; nil for nothing.
    mutating func add(_ delta: String) -> String? {
        guard !delta.isEmpty else { return nil }
        let said = paused && !text.isEmpty ? "\n\n" + delta : delta
        paused = false
        text += said
        return said
    }

    /// The model stopped writing to read.
    mutating func pause() { paused = true }
}

/// A run's reads, counted and answered from its files.
struct ModelReading {
    let files: ModelFiles
    private(set) var count = 0

    init(_ files: ModelFiles) { self.files = files }

    /// What a read of `path` comes to, and the file's text when it is sent.
    mutating func read(_ path: String) -> (outcome: ModelRead, text: String?) {
        guard count < files.maxReads else { return (.overLimit, nil) }
        count += 1
        switch files.file(path)?.content {
        case nil: return (.missing, nil)
        case let .refused(why)?: return (.refused(why), nil)
        case let .text(text)?: return (.sent, text)
        }
    }
}

/// Bytes into lines, however they are cut: a line ends at a newline alone (a JSON string may hold
/// every other separator Unicode has), a carriage return before it dropped.
struct LineSplitter {
    private var line: [UInt8] = []

    mutating func add(_ byte: UInt8) -> Data? {
        guard byte == 0x0A else {
            line.append(byte)
            return nil
        }
        return rest() ?? Data()
    }

    mutating func add(_ chunk: Data) -> [Data] {
        chunk.compactMap { add($0) }
    }

    /// What's left with no newline after it, once no more is coming.
    mutating func rest() -> Data? {
        if line.last == 0x0D { line.removeLast() }
        defer { line.removeAll(keepingCapacity: true) }
        return line.isEmpty ? nil : Data(line)
    }
}
