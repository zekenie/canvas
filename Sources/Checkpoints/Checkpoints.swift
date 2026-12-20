import Automation
import Canvas
import CanvasRPC

// Checkpoints: an agent going back to where a turn of its began. `canvas checkpoint` keeps the file as it is now, named,
// and answers its id; `canvas checkpoints` lists those kept; `canvas rewind` puts the whole file back as one has it, as
// one undo step (Rewind), so ⌘Z or `canvas undo` takes the rewind back. An agent makes one as each turn that changes a
// board begins (the canvas skill says so), and rewinds to the one its last turn began with when told to try again. A
// rewind that would take back what the person changed since says what, and changes nothing, unless forced. They're kept
// while the file is open, the newest 50.
//
// On Automation (its commands), the core's file states (`fileState`, `changes(restoring:)`, `restore`), and Draw, whose
// names (`drawNaming`) say which shapes the person changed. It declares no point, and knows no shipped kind.

extension PluginID {
    public static let checkpoints: PluginID = "checkpoints"
}

/// `canvas checkpoint`, `canvas checkpoints` and `canvas rewind`, and the file's checkpoints they keep (`CheckpointBook`).
/// Every plugin list with it needs `AutomationPlugin`.
public struct CheckpointsPlugin: ListedPlugin {
    public init() {}

    public var id: PluginID { .checkpoints }

    public func register(into registrar: inout PluginRegistrar) {
        let canvas = RPC.commandName
        registrar.service { _ in CheckpointBook() }
        registrar.automationCommand(
            "checkpoint", "Keep the file as it is now, to rewind to later, and say the checkpoint's id.",
            discussion: """
                Make one as each turn that will change a board begins, named for what the turn was asked to do: \
                `\(canvas) rewind` with its id puts the file back as it is now, whatever runs after. A checkpoint is the \
                whole file's, every board of it (--board only picks the file). They're kept while the file is open, the \
                newest \(CheckpointStyle.kept): kept says how many there are now, and dropped the id of the oldest, let go \
                to make room. Nothing on any board changes, and it's no undo step.
                """,
            params: CheckpointParams.self, positionals: ["name"],
            examples: [
                CommandExample(#"\#(canvas) checkpoint "Draw the auth flow""#, "Keep the file as it is before the turn that draws the auth flow."),
            ]
        ) { params, context throws(AutomationError) in
            try checkpoint(params, in: context)
        }
        registrar.automationCommand(
            "checkpoints", "List the file's checkpoints, newest first: what a rewind can go back to.",
            discussion: """
                Each with its id, its name, when it was made (made), how many shapes and file values a rewind to it would \
                change (changes: 0 when the file is as it was then), and how many of those the person changed since \
                (byPerson), which a rewind takes back only with --force.
                """,
            params: CheckpointsParams.self,
            examples: [
                CommandExample("\(canvas) checkpoints", "Every checkpoint of the file in front, newest first."),
            ]
        ) { _, context throws(AutomationError) in
            try listCheckpoints(in: context)
        }
        registrar.automationCommand(
            "rewind", "Put the whole file back as it was at a checkpoint, as one undo step.",
            discussion: """
                Every board of the file goes back as the checkpoint has it, and the file's values: shapes made since are \
                taken out (removed), shapes deleted since are put back (restored), and shapes changed since are put back as \
                they were (reverted). It's one step of the app's undo, Rewind, so ⌘Z or `\(canvas) undo` takes it back, and \
                the checkpoints made after this one stay, so what it took back is a rewind away. If the person changed \
                shapes since that it would take back, it's refused (changed_since), naming them; --force takes those back \
                too. A shape an agent made since goes, whatever the person did to it. Refused while someone presses or \
                types on the board (busy). If the checkpoint hasn't the board the window shows (a subboard made since), the \
                window goes up to one it has, and board says where it is.
                """,
            params: RewindParams.self, positionals: ["checkpoint"],
            examples: [
                CommandExample("\(canvas) rewind 3f9a2c", "Put the file back as it was at checkpoint 3f9a2c."),
                CommandExample("\(canvas) rewind 3f9a2c --dry-run", "Say what it would take back, changing nothing."),
            ]
        ) { params, context throws(AutomationError) in
            try rewind(params, in: context)
        }
    }
}
