import AppKit
import Foundation

/// The words the kit says of a skill's folder, and what it does with them.
@MainActor
enum FolderStyle {
    static let onlyHere = "Only on this board"
    static let notFound = "Folder not found"
    static let otherBoard = "Saved from another board"
    static let otherSkill = "Another skill is saved there"
    static let openTwice = "Saved from another window"
    static let readOnly = "Can only be read"
    static let differs = "Different in the folder"
    static let hides = "hides this project’s"
    static let isHidden = "hidden by the one in your home folder"

    static let alsoChanged = "Also changed in the folder"
    static let alsoRemoved = "Removed from the folder"
    static let pullChanged = "Changed in the folder"
    static let changeNote = "Change Note"

    static let thisProject = "This project"
    static let everyProject = "Every project"
    static let otherFolder = "Other Folder…"

    static let showInFinder = "Show in Finder"
    static let disconnect = "Disconnect from Folder"

    static let saveStep = "Save To Folder"
    static let folderStep = "Folder Changes"
    static let renameStep = "Rename Skill"

    /// How long after a press, a key or a drag was seen to be on it's looked at again.
    static let holdDelay: Duration = .milliseconds(200)

    /// The width of the list of places: a name, then its folder at the far side.
    static let placeTab: CGFloat = 230

    /// The card a new file of the folder gets, before its words are laid out in it.
    static let newFile = CGSize(width: SkillFileStyle.width, height: 120)

    /// Another has the name: said before the name.
    static func taken(_ place: SkillPlace) -> String {
        switch place {
        case .project: "This project already has a"
        case .personal: "Your home folder already has a"
        case .path: "That folder already has a"
        }
    }

    static func tooMuch(_ limit: FolderContents.Limit) -> String {
        switch limit {
        case .files: "Not saved: over \(FolderContents.mostFiles) files"
        case .tooDeep: "Not saved: folders too deep"
        case .page(let path, _): "Not saved: \(path) is over 1 MB"
        case .bytes: "Not saved: over 20 MB"
        }
    }

    static func failed(_ why: String) -> String { "Not saved: \(why)" }

    /// What couldn't be written, and why; nil where there's nothing to say, as a file that changed meanwhile is only read again.
    static func failed(_ problems: [FolderProblem]) -> String? {
        let stuck = problems.filter { $0.why != .changed }
        guard let first = stuck.first else { return nil }
        let what = stuck.count == 1 ? first.path.text : "\(stuck.count) files"
        return switch first.why {
        case .failed(let message): "\(what) not saved: \(message)"
        case .blocked: "\(what) not saved: something else is there"
        case .notHeld: "\(what) not saved: too large for the board"
        case .changed: nil
        }
    }
}

/// What can be answered to what's said of a skill's folder, or of a file changed in it: a button on the card, a line of its menu, and a command.
enum FolderChoice: String, CaseIterable {
    case save, find, again, claim, retry, show, mine, theirs, formula, note, change, text

    @MainActor var title: String {
        switch self {
        case .save: "Save To…"
        case .find: "Find…"
        case .again: "Save Again"
        case .claim: "Use This Board"
        case .retry: "Try Again"
        case .show: FolderStyle.showInFinder
        case .mine: "Keep Mine"
        case .theirs: "Keep Theirs"
        case .formula: "Keep Formula"
        case .note: "Keep Note"
        case .change: "Change Note"
        case .text: "Keep Text"
        }
    }

    @MainActor var choice: CardNotice.Choice { CardNotice.Choice(rawValue, title) }
}
