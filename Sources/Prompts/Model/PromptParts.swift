import Canvas
import Foundation

// What one part of the kit asks another to do. Each protocol is one part's to give: its service of the editor puts itself here as it's made, and
// whoever needs it done asks here, knowing nothing of who does it. A part that isn't there is nil, and nothing is done.

/// A skill's real folder (Folder's).
@MainActor
public protocol SkillSaving: AnyObject {
    /// Save To…: the list of places, by the skill's button.
    func save(_ skill: ShapeID)
    /// A folder picked in an open panel, put on the board as the skill it holds.
    func chooseToOpen()
    /// The skill of this file saved in a folder, if one is.
    func skill(at folder: URL) -> ShapeID?
    /// Whether a skill's folder, or a file in it, is there to be shown.
    func isOnDisk(_ shape: ShapeID) -> Bool
    func showInFinder(_ shape: ShapeID)
    /// Opens a file of a skill in the person's own editor.
    func openInEditor(_ file: ShapeID)
    /// Whether a file's skill has a folder that's been found not to hold it, and the board can't give it one.
    func lacks(_ file: ShapeID) -> Bool
}

/// The skill on its board (Container's).
@MainActor
public protocol SkillKeeping: AnyObject {
    /// Puts the skill in a folder on the board, or goes to it where it's on one already.
    func open(_ folder: URL)
    /// Types in a skill's name.
    func editName(of skill: ShapeID)
}

/// A skill's links, kept read (Page's).
@MainActor
public protocol SkillLinking: AnyObject {
    /// Nil for a shape that isn't a skill. As cheap as a lookup while the skill hasn't changed.
    func links(in skill: ShapeID) -> SkillLinks?
}

/// The front of a prompt's card (Prompt's).
@MainActor
public protocol PromptSending: AnyObject {
    /// What it would send now, asking what's being written on it or one of its turns anew; nil for a shape that isn't a prompt.
    func request(of prompt: ShapeID, at turn: PartID?) -> PromptRequest?
    /// What its button asks now.
    func press(of prompt: ShapeID) -> PromptPress?
    /// Says on the card what keeps it from running, and puts the keys on the first of it: what the button does instead of sending.
    func show(_ obstacles: [PromptRequest.Obstacle], of prompt: ShapeID)
}

/// Running prompts (Run's). A run costs the person money, so only what they press reaches this: never a `canvas` command, a script, Undo, a file
/// being opened, or a run that failed.
@MainActor
public protocol PromptRunning: AnyObject {
    /// Asks what each prompt's button says; one that can't be asked says why on its card, and one that's running goes on.
    func run(_ prompts: [ShapeID])
    /// Asks one of a prompt's turns anew: what came after it goes.
    func run(_ prompt: ShapeID, from turn: PartID)
    /// Stops a prompt's runs, or the one at a place among them.
    func stop(_ prompt: ShapeID, at index: Int?)
    /// Turns the card over, or back; a run goes on.
    func turn(_ prompt: ShapeID)
}

/// What a prompt's button does, by what's on the card.
public struct PromptPress: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// The first turn, and what's said to an answer.
        case run, reply
        /// A turn asked anew: `isNext` where that's what there is to do, its words changed or its answer cut short.
        case again(isNext: Bool)
        /// The same of one that failed.
        case retry
    }

    public var kind: Kind
    /// The turn it asks anew; nil for what's being written.
    public var turn: PartID?
    /// Of several runs of the last turn the one it's for, by its place: asked anew alone, or replied to alone. Nil for all of them.
    public var only: Int?
    /// The runs asked again where they stand, by their places, with the turn and the other runs left as they are: a retry of those that failed
    /// among some that worked. Empty for any other press.
    public var places: [Int]

    public init(_ kind: Kind, turn: PartID? = nil, only: Int? = nil, places: [Int] = []) {
        self.kind = kind
        self.turn = turn
        self.only = only
        self.places = places
    }
}

/// Who does what, for one editor.
@MainActor
public final class PromptParts {
    public weak var folder: (any SkillSaving)?
    public weak var container: (any SkillKeeping)?
    public weak var links: (any SkillLinking)?
    public weak var prompt: (any PromptSending)?
    public weak var runs: (any PromptRunning)?

    public init() {}
}

extension PromptParts: EditorService {}

extension CanvasEditor {
    public var promptParts: PromptParts? { service(PromptParts.self) }

    /// Which files of a skill name which, as Page has them read; read now where it doesn't.
    public func skillLinks(in skill: ShapeID) -> SkillLinks? {
        promptParts?.links?.links(in: skill) ?? SkillContents(of: skill, in: file).map(SkillLinks.init)
    }
}
