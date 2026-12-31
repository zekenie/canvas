import Canvas
import CanvasRPC
import CoreGraphics
import Foundation
import Mentions

// The three kinds, and what a board keeps of each. A skill is a region that holds its files; a file is one file of the skill's folder,
// byte for byte; a prompt is what's asked of a skill. A skill's name and a file's path are their titles (Titles'), and which files a skill
// has is each file's own `container`, the core's, so none of that is here.

/// A skill: a folder with a `SKILL.md` in it, as a region of the board that holds its files.
public struct Skill: BoxShapeProps, Equatable {
    public static let kind: ShapeKind = "skill"
    public static let properties = Properties<Skill>(title: "Skill") {
        Property("frame", \.frame).required()
        Property("folder", \.folder).readOnly().description("The folder it is saved in, once it is. The app keeps it.")
        Property("origin", \.origin).readOnly().description("The plugin it comes from, for one that can only be read.")
    }
    public var frame: CGRect
    /// The folder it's saved in; nil until it's saved. Read `tie(of:)`, which a copy hasn't.
    public var folder: SkillTie?
    /// The path of the plugin's folder it was opened from: a skill that can be read, tried and copied, and not changed. Nil for the person's own.
    public var origin: String?

    public init(frame: CGRect = .zero, folder: SkillTie? = nil, origin: String? = nil) {
        self.frame = frame
        self.folder = folder
        self.origin = origin
    }
    public init() { self.init(frame: .zero) }
}

extension ShapeRecord where Props == Skill {
    /// The folder this skill is saved in: nil for a copy of one that is, whose id isn't the one the tie was made for.
    public var tie: SkillTie? { props.folder.flatMap { $0.owner == id ? $0 : nil } }
}

/// Where a skill is saved, and which skill was: a copy has another id, so it's saved nowhere, however it was copied.
public struct SkillTie: SchemaDefined, Hashable {
    public static let properties = Properties<SkillTie> {
        Property("owner", \.owner).required()
        Property("place", \.place).required()
    }
    /// The skill it was made for. Never renamed by a copy: an id alone names no shape to the core (`ShapeNaming`).
    public var owner: ShapeID
    public var place: SkillPlace

    public init(owner: ShapeID, place: SkillPlace) {
        self.owner = owner
        self.place = place
    }
    public init() { self.init(owner: ShapeID(), place: .path("")) }
}

/// A skill's folder, said so another checkout or another Mac finds its own.
public enum SkillPlace: Hashable, Sendable {
    /// Of the project the board is in: its path from the project's top folder (`.claude/skills/commit-message`).
    case project(String)
    /// Of every project's: its name in the person's own skills folder.
    case personal(String)
    /// Anywhere else, by its absolute path.
    case path(String)
}

/// An object with one member, named for the case.
extension SkillPlace: Codable, SchemaDescribed {
    private enum CodingKeys: String, CodingKey, CaseIterable { case project, personal, path }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        decoder.noteUnknownMembers(besides: CodingKeys.self)
        if let path = try container.decodeIfPresent(String.self, forKey: .project) {
            self = .project(path)
        } else if let name = try container.decodeIfPresent(String.self, forKey: .personal) {
            self = .personal(name)
        } else {
            self = .path(try container.decode(String.self, forKey: .path))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .project(let path): try container.encode(path, forKey: .project)
        case .personal(let name): try container.encode(name, forKey: .personal)
        case .path(let path): try container.encode(path, forKey: .path)
        }
    }

    public static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["oneOf": .array(CodingKeys.allCases.map { key in
            ["type": "object", "properties": [key.rawValue: ["type": "string"]], "required": [.string(key.rawValue)], "additionalProperties": false]
        })]
    }
}

/// One file of a skill. Its path in the folder is its title (`examples.md`, `reference/examples.md`), and the main page is the one at
/// `SKILL.md`. A page is its text; anything else is an asset, whose text is empty.
public struct SkillFile: BoxShapeProps, Equatable {
    public static let kind: ShapeKind = "skill-file"
    public static let properties = Properties<SkillFile>(title: "Skill File") {
        Property("frame", \.frame).required()
        Property("text", \.text).description("The file as it is, in markdown. Links to the skill's other files are ordinary markdown links.")
            .keywords(["contentMediaType": .string(PullMarker.mediaType)])
        Property("open", \.open).unlisted()
        Property("links", \.links).unlisted()
        Property("asset", \.asset).unlisted()
        Property("fold", \.fold).unlisted()
    }
    public var frame: CGRect
    /// The file, byte for byte: the front matter of `SKILL.md` is in it. Where a pull's lines go is its marker (`PullMarker`).
    public var text: String
    /// The headings open on a card that's folded, by their anchors.
    public var open: [String]
    /// What its links were last found to go to: a cache, so a rename knows which links are its own. The text is what says the links.
    public var links: [PageLink]
    /// What it is when it isn't a page.
    public var asset: FileAsset?
    /// How much of it its card shows: a skill opened from its folder has each file but `SKILL.md` as one line.
    public var fold: FileFold

    public init(frame: CGRect = .zero, text: String = "", open: [String] = [], links: [PageLink] = [], asset: FileAsset? = nil,
                fold: FileFold = .card) {
        self.fold = fold
        self.frame = frame
        self.text = text
        self.open = open
        self.links = links
        self.asset = asset
    }
    public init() { self.init(frame: .zero) }

    /// Whether it's a page, markdown to read and write: anything but an asset.
    public var isPage: Bool { asset == nil }
}

/// How much of a file its card shows.
public enum FileFold: String, CaseIterable, Codable, Sendable {
    /// All of it, under its name in a pill: a file made on the board.
    case card
    /// Its name and how long it is, on one line.
    case line
    /// A line opened: the same line, and its headings under it.
    case opened
}

extension FileFold: SchemaDescribed {
    public static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "string", "enum": .array(allCases.map { .string($0.rawValue) })]
    }
}

/// Where a link of a page's text goes: the path and the heading as written, and the file it was found to be.
public struct PageLink: SchemaDefined, Hashable {
    public static let properties = Properties<PageLink> {
        Property("path", \.path).required()
        Property("anchor", \.anchor)
        Property("target", \.target)
    }
    /// As the text says it, from the page's own folder.
    public var path: String
    public var anchor: String?
    /// The file it goes to; nil while there is none.
    public var target: ShapeID?

    public init(path: String, anchor: String? = nil, target: ShapeID? = nil) {
        self.path = path
        self.anchor = anchor
        self.target = target
    }
    public init() { self.init(path: "") }
}

extension PageLink: ShapeNaming {
    public func forEachNamedShape(_ body: (ShapeID) -> Void) { target.map(body) }
    public func renamingShapes(_ rename: (ShapeID) -> ShapeID?) -> PageLink {
        PageLink(path: path, anchor: anchor, target: target.map { rename($0) ?? $0 })
    }
    public func forEachNamingLeaf(_ body: (any ShapeNaming) -> Void) { body(self) }
}

/// A file of a skill that isn't a page: a script, a picture, anything else. The board holds it whole where it's small.
public struct FileAsset: SchemaDefined, Hashable {
    public static let properties = Properties<FileAsset> {
        Property("size", \.size).required()
        Property("hash", \.hash).required()
        Property("mode", \.mode)
        Property("firstLines", \.firstLines)
        Property("base64", \.base64)
    }
    /// The most bytes a board holds of one: past it, the file is in its folder alone.
    public static let mostHeld = 256 * 1024

    /// In bytes.
    public var size: Int
    /// SHA-256 of its bytes, in hexadecimal.
    public var hash: String
    /// Its permissions, as `chmod` has them.
    public var mode: Int
    /// What its card shows of a script; empty for what isn't text.
    public var firstLines: String
    /// Its bytes, in base 64; nil for one larger than `mostHeld`.
    public var base64: String?

    public init(size: Int, hash: String, mode: Int = 0o644, firstLines: String = "", base64: String? = nil) {
        self.size = size
        self.hash = hash
        self.mode = mode
        self.firstLines = firstLines
        self.base64 = base64
    }
    public init() { self.init(size: 0, hash: "") }

    /// Its bytes, where the board holds them.
    public var data: Data? { base64.flatMap { Data(base64Encoded: $0) } }
}

/// A prompt: a talk with a model. What was asked is its turns, oldest first, and what is being written its text; what was answered is the file's
/// (`KeptAnswers`), by turn. The skills it tries are the arrows from them, and nothing here.
public struct PromptCard: BoxShapeProps, Equatable {
    public static let kind: ShapeKind = "prompt-card"
    public static let properties = Properties<PromptCard>(title: "Prompt") {
        Property("frame", \.frame).required()
        Property("text", \.text).description("What will be asked next. `{{name}}` is where something put in the row of that name goes; a mention sends the whole card.")
        Property("blanks", \.blanks).readOnly().description("What is in each row.")
        Property("turns", \.turns).readOnly().description("What was asked so far, in order.")
        Property("edits", \.edits).unlisted()
        Property("before", \.before).unlisted()
        Property("models", \.models).description("The models it runs on, once each. None is the one the app starts with.")
        Property("effort", \.effort).description("How hard the model thinks. Empty is the model's own.")
        Property("picks", \.picks).description("Whether the model is offered its skills by their descriptions and loads what it chooses. Unset: with two or more.")
    }
    public var frame: CGRect
    public var text: MentionText
    /// A row each, for the names its text has and for those it had, so a name typed again has what was in it.
    public var blanks: [PromptBlank]
    public var turns: [PromptTurn]
    /// What some of its turns would say instead, each by its turn's id: asked by Run Again, dropped by Escape.
    public var edits: [PromptTurn]
    /// The talk as it was before one of its turns was asked anew: from where the two part.
    public var before: PromptBranch?
    public var models: [String]
    public var effort: String
    /// Whether the model chooses among the skills (`Claude picks`): nil goes by how many there are.
    public var picks: Bool?

    public init(frame: CGRect = .zero, text: MentionText = "", blanks: [PromptBlank] = [], turns: [PromptTurn] = [], edits: [PromptTurn] = [],
                before: PromptBranch? = nil, models: [String] = [], effort: String = "", picks: Bool? = nil) {
        self.picks = picks
        self.frame = frame
        self.text = text
        self.blanks = blanks
        self.turns = turns
        self.edits = edits
        self.before = before
        self.models = models
        self.effort = effort
    }
    public init() { self.init(frame: .zero) }
}

/// What was asked once: its words and what was in their blanks. Asked anew, it has another id, so what was answered to it stays its own.
public struct PromptTurn: SchemaDefined, Hashable {
    public static let properties = Properties<PromptTurn> {
        Property("id", \.id).required()
        Property("text", \.text)
        Property("blanks", \.blanks)
        Property("heard", \.heard)
        Property("edited", \.edited)
    }
    /// A part of its card: a copy keeps it, and so has its answers.
    public var id: PartID
    public var text: MentionText
    public var blanks: [PromptBlank]
    /// The cards it held, as they were when it was asked. Empty for words not asked yet.
    public var heard: [PromptHeard]
    /// Its answers the person wrote over, as they read now. What came stays as it came, among the file's (`KeptAnswers`).
    public var edited: [EditedAnswer]

    public init(id: PartID = PartID(), text: MentionText = "", blanks: [PromptBlank] = [], heard: [PromptHeard] = [], edited: [EditedAnswer] = []) {
        self.id = id
        self.text = text
        self.blanks = blanks
        self.heard = heard
        self.edited = edited
    }
    public init() { self.init(text: "") }
}

extension PromptTurn: ShapeNaming {}

/// One of a turn's answers as the person has it, in place of what came: which of its runs' it is, by its place, and all of its words.
public struct EditedAnswer: SchemaDefined, Hashable {
    public static let properties = Properties<EditedAnswer> {
        Property("run", \.run)
        Property("text", \.text).required()
    }
    public var run: Int
    public var text: String

    public init(run: Int = 0, text: String) {
        self.run = run
        self.text = text
    }
    public init() { self.init(text: "") }

    /// Letter for letter: one word spelled two ways is an edit, as its offsets differ.
    public static func == (a: EditedAnswer, b: EditedAnswer) -> Bool { a.run == b.run && a.text.utf8.elementsEqual(b.text.utf8) }
}

extension EditedAnswer: ShapeNaming {}

/// A card as a turn held it when it was asked: what it was called, the words that stood in the sentence for it, and what it sent. Everything said
/// of the turn afterwards goes by this, never by the board.
public struct PromptHeard: SchemaDefined, Hashable {
    public static let properties = Properties<PromptHeard> {
        Property("card", \.card).required()
        Property("name", \.name).required()
        Property("words", \.words)
        Property("sent", \.sent)
    }
    public var card: ShapeID
    public var name: String
    /// A note's words; nil for a card that's a pill.
    public var words: String?
    /// What went for it, as texts are kept by (`KeptAnswers.id(of:)`): the card says something else once its words are another's.
    public var sent: String

    public init(card: ShapeID, name: String, words: String? = nil, sent: String = "") {
        self.card = card
        self.name = name
        self.words = words
        self.sent = sent
    }
    public init() { self.init(card: ShapeID(), name: "") }
}

extension PromptHeard: ShapeNaming {
    public func forEachNamedShape(_ body: (ShapeID) -> Void) { body(card) }
    public func renamingShapes(_ rename: (ShapeID) -> ShapeID?) -> PromptHeard { PromptHeard(card: rename(card) ?? card, name: name, words: words, sent: sent) }
    public func forEachNamingLeaf(_ body: (any ShapeNaming) -> Void) { body(self) }
}

/// The other side of a talk from where it was asked anew: how many of the card's turns the two share, and what followed them.
public struct PromptBranch: SchemaDefined, Hashable {
    public static let properties = Properties<PromptBranch> {
        Property("from", \.from).required()
        Property("turns", \.turns)
    }
    public var from: Int
    public var turns: [PromptTurn]

    public init(from: Int, turns: [PromptTurn] = []) {
        self.from = from
        self.turns = turns
    }
    public init() { self.init(from: 0) }
}

extension PromptBranch: ShapeNaming {}

extension PromptBranch {
    /// `from` as a place among `count` turns: a board made by hand holds any number.
    public func parting(among count: Int) -> Int { max(0, min(from, count)) }
}

/// Words to ask with, and what's in their blanks: what's being written on a card, or one of its turns.
public protocol PromptAsking {
    var text: MentionText { get set }
    var blanks: [PromptBlank] { get set }
    /// The cards as they were when it was asked; empty for what's still being written, which goes by the board.
    var heard: [PromptHeard] { get }
}

extension PromptCard {
    /// Whether the model chooses, with so many skills joined.
    public func claudePicks(among joined: Int) -> Bool { picks ?? (joined > 1) }
}

extension PromptCard: PromptAsking {
    public var heard: [PromptHeard] { [] }
}
extension PromptTurn: PromptAsking {}

/// A `{{name}}` of a prompt and the cards put in it: it runs once for each.
public struct PromptBlank: SchemaDefined, Hashable {
    public static let properties = Properties<PromptBlank> {
        Property("name", \.name).required()
        Property("values", \.values)
    }
    public var name: String
    public var values: [PromptValue]

    public init(name: String, values: [PromptValue] = []) {
        self.name = name
        self.values = values
    }
    public init() { self.init(name: "") }
}

extension PromptBlank: ShapeNaming {}

/// A card in a prompt's row, by name: it stays when the card is deleted, so the row can say which it was.
public struct PromptValue: SchemaDefined, Hashable {
    public static let properties = Properties<PromptValue> {
        Property("card", \.card).required()
        Property("label", \.label).required()
        Property("turn", \.turn)
        Property("run", \.run)
    }
    public var card: ShapeID
    /// What it was called when it was put in.
    public var label: String
    /// Of a prompt, which of its turns' answers it is, and of several runs of that turn which; nil is its latest.
    public var turn: PartID?
    public var run: Int?

    public init(card: ShapeID, label: String, turn: PartID? = nil, run: Int? = nil) {
        self.card = card
        self.label = label
        self.turn = turn
        self.run = run
    }
    public init() { self.init(card: ShapeID(), label: "") }
}

extension PromptValue: ShapeNaming {
    public func forEachNamedShape(_ body: (ShapeID) -> Void) { body(card) }
    public func renamingShapes(_ rename: (ShapeID) -> ShapeID?) -> PromptValue { PromptValue(card: rename(card) ?? card, label: label, turn: turn, run: run) }
    public func forEachNamingLeaf(_ body: (any ShapeNaming) -> Void) { body(self) }
}
