import Canvas
import CanvasRPC
import DrawScript

// `canvas undo` and `canvas redo`: the app's Edit › Undo and Redo, run for an agent. A file has one history, the person's
// steps and every agent's in the order they were made, so an undo takes back the newest step whoever made it, as ⌘Z does,
// and the answer says what it was called and whether an agent made it. A step made on another board shows that board
// first, as ⌘Z does. Refused while someone presses or types on the board, rather than cut them off: ending their typing
// would close it as the newest step, and the undo would take back their typing.

struct UndoParams: SchemaDefined {
    static let properties = Properties<UndoParams>(title: "undo") {}
}

struct RedoParams: SchemaDefined {
    static let properties = Properties<RedoParams>(title: "redo") {}
}

/// What `undo` and `redo` say: the step taken back (`undid`) or put back (`redid`), where the window is now (the board the
/// step was made on), and whether there's a step to undo and one to redo after it.
struct UndoResult: Encodable, Sendable {
    struct Step: Encodable, Sendable {
        /// What it's called, as Edit › Undo says it: none for a step nothing named.
        var name: String?
        var byAgent: Bool
    }

    var undid: Step?
    var redid: Step?
    var board: ShowResult.Shown
    var canUndo: Bool
    var canRedo: Bool
}

/// Runs `canvas undo` (`redo` false) or `canvas redo`.
@MainActor
func undo(redo: Bool, in context: AutomationContext) throws(AutomationError) -> UndoResult {
    let editor = try context.board()
    let busy = ScriptError.Reason.busy.rawValue
    guard editor.session == nil, !editor.undoHistory.isPressHeld else {
        throw AutomationError("someone is pressing on this board", reason: busy, hint: "try again in a moment")
    }
    guard editor.editingShapeID == nil else {
        throw AutomationError("someone is typing on this board", reason: busy, hint: "try again in a moment")
    }
    guard redo ? editor.canRedo : editor.canUndo else {
        throw redo ? AutomationError("there's nothing to redo", reason: "nothing_to_redo", hint: "only what undo took back last can be redone, until something else changes the file")
            : AutomationError("there's nothing to undo", reason: "nothing_to_undo")
    }
    guard let step = redo ? editor.redo(byAgent: true) : editor.undo(byAgent: true) else {
        throw AutomationError("the step to \(redo ? "redo" : "undo") can't be applied now", reason: busy, hint: "try again in a moment")
    }
    let said = UndoResult.Step(name: step.name, byAgent: step.byAgent)
    return UndoResult(undid: redo ? nil : said, redid: redo ? said : nil,
                      board: ShowResult.Shown(shows: editor.board.description, showsPath: editor.boardPath.map(\.description)),
                      canUndo: editor.canUndo, canRedo: editor.canRedo)
}
