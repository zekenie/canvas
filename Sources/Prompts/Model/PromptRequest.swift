import Canvas
import Foundation
import LanguageModels

/// What a prompt would send if its button were pressed now: a run for each value of each blank on each model, each going on from what was answered
/// before it, whole. Made from a copy of the file, so a run goes by what was there when it was pressed.
public struct PromptRequest: Sendable, Equatable {
    /// Why nothing can be sent yet.
    public enum Obstacle: Sendable, Hashable {
        case noWords
        /// A blank with nothing in it.
        case needed(blank: String)
        /// A card that was in a blank, or in the words where `blank` is nil, and has been deleted.
        case gone(blank: String?, label: String)
        /// A card in it that has no words to send: a picture. `blank` as above.
        case notText(blank: String?, label: String)
        /// A prompt named in it that has no answer yet.
        case noAnswer(prompt: ShapeID)
        case retired(model: String)
        /// Over what the model can take, in tokens.
        case tooLong(model: String, most: Int)
        /// More runs than a press may start.
        case tooMany(runs: Int)
    }

    /// The most runs a press starts. Past it only those of each row's first card are made, and none is sent.
    public static let mostRuns = 100

    public struct File: Sendable, Equatable {
        public enum Content: Sendable, Equatable {
            case text(String)
            /// It's there and isn't given, in the words the model is told.
            case refused(String)
        }
        public let path: FilePath
        public let file: ShapeID
        public let content: Content
        /// How many cards of the board its pulled lines come from, and whether each is a note: what's said of it where what's sent is.
        public let pulled: Int
        public let pulledAreNotes: Bool
        /// The skill it's in.
        public let skill: ShapeID?

        public init(_ path: FilePath, of file: ShapeID, _ content: Content, in skill: ShapeID? = nil, pulled: Int = 0, areNotes: Bool = false) {
            self.skill = skill
            self.path = path
            self.file = file
            self.content = content
            self.pulled = pulled
            pulledAreNotes = areNotes
        }
    }

    /// One of the skills joined to it.
    public struct Skill: Sendable, Equatable {
        /// A file's path inside it, of one given as the model named it, under its folder or not.
        func relative(_ path: String) -> String { path.hasPrefix(folder + "/") ? String(path.dropFirst(folder.count + 1)) : path }

        public let name: String
        public let skill: ShapeID
        /// Its `SKILL.md`.
        public let page: ShapeID?
        /// Its line of the list the model is offered: its name and its description.
        public let listing: String
        /// Its `SKILL.md`'s words, without the front matter.
        public let text: String
        /// Another's name stands in its place, so it's neither offered nor loaded.
        public let isHidden: Bool

        public init(_ name: String, skill: ShapeID, page: ShapeID? = nil, description: String = "", _ text: String, isHidden: Bool = false) {
            self.name = name
            self.skill = skill
            self.page = page
            listing = Self.line(name, description)
            self.text = text
            self.isHidden = isHidden
        }

        private static func line(_ name: String, _ description: String) -> String {
            description.isEmpty ? "- \(name)" : "- \(name): \(description)"
        }

        /// What a `SKILL.md` says of when to use it: its description, else its first words, as Claude Code goes by.
        static func description(of page: String) -> String {
            FrontMatter(page)?.description.flatMap { $0.isEmpty ? nil : $0 }
                ?? FrontMatter.body(of: page).split(whereSeparator: \.isNewline).first { !$0.hasPrefix("#") }.map(String.init) ?? ""
        }

        static func listing(_ name: String, described page: String) -> String { line(name, description(of: page)) }

        /// The folder its files are under, where several skills' files are among one another.
        public var folder: String { name.replacingOccurrences(of: "/", with: "-") }
    }

    /// The skills a run goes with, and how the model comes by each.
    public struct Skills: Sendable, Equatable {
        /// In the order they're offered in.
        public let joined: [Skill]
        /// The model chooses among them by their descriptions; else each is loaded.
        public let picks: Bool
        /// The one the turn's words name first (`/name`), loaded whatever it chooses.
        public let put: String?

        public init(_ joined: [Skill] = [], picks: Bool = false, put: String? = nil) {
            self.joined = joined
            self.picks = picks
            self.put = put
        }

        public var offered: [Skill] { joined.filter { !$0.isHidden } }
        /// Whether their files are told apart by their names.
        var isFoldered: Bool { offered.count > 1 }

        /// Where a skill's file is read, as the model names it.
        public func path(_ path: String, of skill: Skill) -> String { isFoldered ? "\(skill.folder)/\(path)" : path }

        /// Those in the system prompt from the start: none where the model chooses.
        public var loaded: [Skill] { picks ? [] : offered.filter { !$0.text.isEmpty } }
        /// The one put before the turn's words, where it isn't loaded already.
        public var forced: Skill? { picks ? offered.first { $0.name == put && !$0.text.isEmpty } : nil }

        /// A skill's words as they're loaded: where several are about, under where its files are.
        public func words(of skill: Skill) -> String {
            isFoldered ? "\(Self.baseDirectory) \(skill.folder)\n\n\(skill.text)" : skill.text
        }

        static let baseDirectory = "Base directory for this skill:"

        /// What says how to load one of those offered, over their list: as near Claude Code's own words as reading a file allows.
        public var how: String {
            let file = isFoldered ? "<name>/SKILL.md" : "SKILL.md"
            return "A skill is a packaged set of instructions the user or project has set up for a particular kind of task. When the task at hand is "
                + "one a listed skill covers, read its \(file) first, before anything else: its instructions then stand for you to follow in place of your "
                + "default approach.\n\nThe following skills are available:"
        }

        /// The system prompt; nil for none.
        public var system: String? {
            if picks {
                let offered = offered
                return offered.isEmpty ? nil : how + "\n\n" + offered.map(\.listing).joined(separator: "\n")
            }
            let loaded = loaded
            return loaded.isEmpty ? nil : loaded.map(words).joined(separator: "\n\n")
        }

        /// A turn's words with the skill they name put before them.
        public func saying(_ message: String) -> String {
            guard let forced else { return message }
            return "<skill name=\"\(forced.name)\">\n\(words(of: forced))\n</skill>\n\n" + message
        }

        /// The one the words of a turn name at their start, `/name`, of those offered.
        public func named(in text: String) -> String? {
            guard text.hasPrefix("/") else { return nil }
            let word = text.dropFirst().prefix { !$0.isWhitespace }
            return offered.first { $0.name == word }?.name
        }

        func naming(_ put: String?) -> Skills { Skills(joined, picks: picks, put: put) }
    }

    /// A turn before, as it goes again: the words as they were said, what was read to answer them as it is now, and the answer.
    public struct Exchange: Sendable, Equatable {
        /// The turn it was: a thread passed over for some has fewer than another, so they're told apart by this, never by their places.
        public let turn: PartID
        public let you: String
        public let read: [Read]
        public let claude: String
        /// The answer is the person's words over what came.
        public let isEdited: Bool

        public init(turn: PartID, you: String, read: [Read] = [], claude: String = "", isEdited: Bool = false) {
            self.turn = turn
            self.you = you
            self.read = read
            self.claude = claude
            self.isEdited = isEdited
        }

        public struct Read: Sendable, Equatable {
            public let path: String
            public let text: String
            /// The file it was and the skill that's in, for one that was read; nil for a skill's own words.
            public let file: ShapeID?
            public let skill: ShapeID?

            public init(_ path: String, _ text: String, file: ShapeID? = nil, in skill: ShapeID? = nil) {
                self.file = file
                self.skill = skill
                self.path = path
                self.text = text
            }
        }

        var tokens: Int { ModelTokens.estimate(you) + read.reduce(0) { $0 + ModelTokens.estimate($1.text) } + ModelTokens.estimate(claude) }
    }

    public struct Run: Sendable, Equatable {
        public let model: String
        /// Nil for a model that takes none.
        public let effort: String?
        /// What each blank holds, by the blank's name, those of the turns before it among them.
        public let filled: [String: PromptValue]
        public let skills: Skills
        /// The turns before it, oldest first, and which of the last one's answers it goes on from, by its place.
        public let earlier: [Exchange]
        public let from: Int
        public let message: String
        /// The skill's other files, read only where the model asks.
        public let files: [File]

        public init(model: String, effort: String? = nil, filled: [String: PromptValue] = [:], skills: Skills = Skills(), earlier: [Exchange] = [],
                    from: Int = 0, message: String, files: [File] = []) {
            self.model = model
            self.effort = effort
            self.filled = filled
            self.skills = skills
            self.earlier = earlier
            self.from = from
            self.message = message
            self.files = files
        }

        /// About how many tokens go with the press: a file not read yet isn't among them until it is.
        public var tokens: Int {
            ModelTokens.estimate(skills.system ?? "") + earlier.reduce(0) { $0 + $1.tokens } + ModelTokens.estimate(skills.saying(message))
        }

        /// The files no turn before it has read.
        public var unread: [File] {
            let read = Set(earlier.flatMap(\.read).map(\.path))
            return files.filter { !read.contains($0.path.text) }
        }

        /// It as a model is asked it.
        public func asked(maxTokens: Int) -> ModelRequest {
            let given = files.map { file in
                switch file.content {
                case .text(let text): ModelFiles.File(file.path.text, text: text)
                case .refused(let why): ModelFiles.File(file.path.text, refused: why)
                }
            }
            let before = earlier.flatMap { turn -> [ModelMessage] in
                // Nothing came of it, so nothing is said of what it read either.
                guard !turn.claude.isEmpty else { return [.user(turn.you)] }
                return [.user(turn.you, reading: turn.read.map { ModelFiles.File($0.path, text: $0.text) }), .assistant(turn.claude)]
            }
            return ModelRequest(system: skills.system, messages: before + [.user(skills.saying(message))], maxTokens: maxTokens, model: .named(model), effort: effort,
                                files: given.isEmpty ? nil : ModelFiles(given))
        }
    }

    /// The turn it asks anew; nil where it asks what's being written.
    public let turn: PartID?
    public let runs: [Run]
    /// How many a press asks for: what the rows and the models multiply to, counted without making them.
    public let count: Int
    /// In the order the card shows what they're about; none where it may run.
    public let obstacles: [Obstacle]
    /// The cards the turn holds, as they were: kept with it.
    public let heard: [PromptHeard]

    public init(at turn: PartID? = nil, runs: [Run], count: Int? = nil, obstacles: [Obstacle] = [], heard: [PromptHeard] = []) {
        self.turn = turn
        self.runs = runs
        self.count = count ?? runs.count
        self.obstacles = obstacles
        self.heard = heard
    }

    /// The most the model it's too long for takes.
    var most: Int? { obstacles.lazy.compactMap { if case .tooLong(_, let most) = $0 { most } else { nil } }.min() }

    /// The same going on from one alone of the last turn's answers, by its place: on the model it was, where that's among those there are.
    func goingOn(from place: Int, on model: String) -> PromptRequest {
        let from = runs.filter { $0.from == place }, own = from.filter { $0.model == model }
        return PromptRequest(at: turn, runs: own.isEmpty ? from : own, obstacles: obstacles, heard: heard)
    }

    /// The runs that failed, to be asked again where they are: each on its model, with what was put in for it and the message as it was sent,
    /// after the talk and with the skills as they are now. Nothing on the board keeps a message that was sent from going again.
    func retrying(_ failed: [(run: PromptRun, message: String?)]) -> PromptRequest {
        let made = failed.compactMap { one -> Run? in
            let cards = one.run.filled.mapValues(\.card), after = runs.filter { $0.from == one.run.from }
            guard let match = after.first(where: { $0.model == one.run.model && $0.filled.mapValues(\.card) == cards })
                ?? after.first(where: { $0.filled.mapValues(\.card) == cards }) ?? after.first ?? runs.first else { return nil }
            return Run(model: one.run.model, effort: one.run.effort.isEmpty ? nil : one.run.effort, filled: one.run.filled, skills: match.skills,
                       earlier: match.earlier, from: one.run.from, message: one.message ?? match.message, files: match.files)
        }
        let models = Set(made.map(\.model))
        return PromptRequest(at: turn, runs: made, obstacles: obstacles.filter {
            switch $0 {
            case .retired(let model), .tooLong(let model, _): models.contains(model)
            default: false
            }
        }, heard: heard)
    }

    /// The same for one run alone: the one of a run's cards on its model, and nothing else in the way of it.
    func only(_ run: PromptRun) -> PromptRequest {
        let cards = run.filled.mapValues(\.card)
        let one = runs.first { $0.model == run.model && $0.filled.mapValues(\.card) == cards } ?? runs.first { $0.filled.mapValues(\.card) == cards } ?? runs.first
        return PromptRequest(at: turn, runs: one.map { [$0] } ?? [], obstacles: obstacles.filter { if case .tooMany = $0 { false } else { true } }, heard: heard)
    }
}
