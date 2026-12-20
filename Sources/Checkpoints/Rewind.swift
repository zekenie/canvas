import Automation
import Canvas
import CanvasRPC
import Draw
import Foundation

// What `checkpoint`, `checkpoints` and `rewind` take, do and say.

struct CheckpointParams: SchemaDefined {
    static let properties = Properties<CheckpointParams>(title: "checkpoint") {
        Property("name", \.name).maxLength(CheckpointStyle.nameLength).keywords(["x-value-name": "name"])
            .description("What it's kept before, in a few words: the request a turn begins with.")
    }
    var name = ""
}

struct CheckpointsParams: SchemaDefined {
    static let properties = Properties<CheckpointsParams>(title: "checkpoints") {}
}

struct RewindParams: SchemaDefined {
    static let properties = Properties<RewindParams>(title: "rewind") {
        Property("checkpoint", \.checkpoint).required().keywords(["x-value-name": "id"])
            .description("The checkpoint to go back to: the id checkpoint answered.")
        Property("force", \.force).description("Take back what the person changed since too.")
        Property("dryRun", \.dryRun).description("Work everything out and say what would happen, changing nothing.")
    }
    var checkpoint = ""
    var force = false
    var dryRun = false
}

/// Where the window is: `root` or the id of the shape that holds the board, as `show` says it, and the boards from the root down.
struct BoardShown: Encodable, Sendable {
    var shows: String
    var showsPath: [String]

    @MainActor
    init(_ editor: CanvasEditor) {
        shows = editor.board.description
        showsPath = editor.boardPath.map(\.description)
    }
}

/// What `checkpoint` says: the id to rewind to, the name, how many checkpoints the file has now, and the oldest let go to
/// make room, if one was.
struct CheckpointResult: Encodable, Sendable {
    var id: String
    var name: String?
    var kept: Int
    var dropped: String?
}

/// What `checkpoints` says: each, newest first.
struct CheckpointsResult: Encodable, Sendable {
    struct Listed: Encodable, Sendable {
        var id: String
        var name: String?
        /// When it was made, in ISO 8601.
        var made: String
        /// How many shapes and file values a rewind to it would change.
        var changes: Int
        /// How many of those the person changed since.
        var byPerson: Int
    }

    var checkpoints: [Listed]
}

/// What `rewind` says: the checkpoint, what it took back (or would, on a dry run) and where the window is.
struct RewindResult: Encodable, Sendable {
    struct Rewound: Encodable, Sendable {
        var id: String
        var name: String?
    }

    var rewound: Rewound
    /// Shapes made since, taken out.
    var removed = 0
    /// Shapes deleted since, put back.
    var restored = 0
    /// Shapes changed since, put back as they were.
    var reverted = 0
    var board: BoardShown
    var dryRun: Bool?
}

/// Runs `canvas checkpoint`.
@MainActor
func checkpoint(_ params: CheckpointParams, in context: AutomationContext) throws(AutomationError) -> CheckpointResult {
    let editor = try context.board()
    let book = try book(of: editor)
    let name = params.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let (made, dropped) = book.make(named: name.isEmpty ? nil : name, in: editor)
    return CheckpointResult(id: made.id, name: made.name, kept: book.checkpoints.count, dropped: dropped?.id)
}

/// Runs `canvas checkpoints`.
@MainActor
func listCheckpoints(in context: AutomationContext) throws(AutomationError) -> CheckpointsResult {
    let editor = try context.board()
    let book = try book(of: editor)
    return CheckpointsResult(checkpoints: book.checkpoints.reversed().map { checkpoint in
        let changes = editor.changes(restoring: checkpoint.state)
        let theirs = changes.map { book.theirs(checkpoint, changes: $0) }
        return CheckpointsResult.Listed(id: checkpoint.id, name: checkpoint.name, made: checkpoint.made.formatted(.iso8601),
                                        changes: changes.map { $0.shapeIDs.union($0.elsewhere).count + $0.fileValues.count } ?? 0,
                                        byPerson: theirs.map { $0.shapes.count + $0.values.count } ?? 0)
    })
}

/// Runs `canvas rewind`: refused while someone presses or types, and, unless forced, when it would take back what the person
/// changed since; else the file put back (on a dry run, only worked out).
@MainActor
func rewind(_ params: RewindParams, in context: AutomationContext) throws(AutomationError) -> RewindResult {
    let canvas = RPC.commandName
    let editor = try context.board()
    let book = try book(of: editor)
    let id = params.checkpoint.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let checkpoint = book.checkpoint(id) else {
        throw AutomationError("there's no checkpoint \(id) in this file", reason: "unknown_checkpoint",
                              hint: "`\(canvas) checkpoints` lists them; they're kept while the file is open")
    }
    guard editor.session == nil, !editor.undoHistory.isPressHeld else {
        throw AutomationError("someone is pressing on this board", reason: "busy", hint: "try again in a moment")
    }
    guard editor.editingShapeID == nil else {
        throw AutomationError("someone is typing on this board", reason: "busy", hint: "try again in a moment")
    }
    guard let changes = editor.changes(restoring: checkpoint.state) else {
        throw AutomationError("the checkpoint isn't this file's", reason: "internal")
    }
    if !params.force { try refuseTheirs(book.theirs(checkpoint, changes: changes), since: checkpoint, in: editor) }
    var result = RewindResult(rewound: RewindResult.Rewound(id: checkpoint.id, name: checkpoint.name), board: BoardShown(editor))
    let now = editor.file, then = checkpoint.state.file
    for shape in changes.shapeIDs.union(changes.elsewhere) {
        switch (now.record(shape) != nil, then.record(shape) != nil) {
        case (true, false): result.removed += 1
        case (false, true): result.restored += 1
        case (true, true): result.reverted += 1
        case (false, false): break
        }
    }
    if params.dryRun {
        result.dryRun = true
        return result
    }
    guard editor.restore(checkpoint.state, named: CheckpointStyle.stepName) else {
        throw AutomationError("the file can't be changed now", reason: "busy", hint: "try again in a moment")
    }
    result.board = BoardShown(editor)
    return result
}

/// Refuses a rewind that would take back what the person changed since `checkpoint`: the shapes by their titles (else their ids,
/// as a script names one), the file's values by their keys.
@MainActor
private func refuseTheirs(_ theirs: (shapes: [ShapeID], values: [PropertyKey]), since checkpoint: CheckpointBook.Checkpoint,
                          in editor: CanvasEditor) throws(AutomationError) {
    guard !theirs.shapes.isEmpty || !theirs.values.isEmpty else { return }
    let named = theirs.shapes.map { id -> (id: ShapeID, title: String?) in
        // A shape the person deleted since is the checkpoint's.
        let record = editor.shape(inFile: id) ?? checkpoint.state.file.record(id)
        return (id, record.flatMap { editor.registry.drawNaming?.name($0, editor.registry) })
    }
    var said: [String] = []
    if !named.isEmpty {
        let shown = named.prefix(CheckpointStyle.namedAtMost).map { $0.title.map(quoted) ?? "#\($0.id)" }
        let more = named.count - shown.count
        said.append("\(named.count == 1 ? "a shape" : "\(named.count) shapes") (\(shown.joined(separator: ", "))\(more > 0 ? " and \(more) more" : ""))")
    }
    if !theirs.values.isEmpty {
        said.append("the file's \(theirs.values.map(\.rawValue).joined(separator: ", "))")
    }
    let shapes = JSON.array(named.map { shape in
        var item: [String: JSON] = ["id": .string(shape.id.description)]
        if let title = shape.title { item["title"] = .string(title) }
        return .object(item)
    })
    throw AutomationError("since checkpoint \(checkpoint.id) the person changed \(said.joined(separator: " and ")), which the rewind would take back",
                          reason: "changed_since",
                          hint: "ask them first: `\(RPC.commandName) rewind \(checkpoint.id) --force` takes those back too",
                          details: ["shapes": shapes, "fileValues": .array(theirs.values.map { .string($0.rawValue) })])
}

/// The file's checkpoints: there whenever the plugin is.
@MainActor
private func book(of editor: CanvasEditor) throws(AutomationError) -> CheckpointBook {
    guard let book = editor.checkpoints else { throw AutomationError("this file keeps no checkpoints", reason: "internal") }
    return book
}

/// What Checkpoints keeps and says.
enum CheckpointStyle {
    /// How many checkpoints a file keeps, the newest.
    static let kept = 50
    /// What the rewind's undo step is called: Edit › Undo Rewind.
    static let stepName = "Rewind"
    /// The longest name, in characters.
    static let nameLength = 200
    /// How many shapes a refusal names in its message; its details name them all.
    static let namedAtMost = 10

    /// A new checkpoint's id: six hex digits, which a file's other checkpoints don't have, nor, most likely, one made before
    /// the app last opened it, so an id kept from then names nothing rather than another.
    static func newID() -> String { String(UUID().uuidString.prefix(6)).lowercased() }
}
