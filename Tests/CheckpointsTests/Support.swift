import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Checkpoints
import CoreGraphics
import Draw
import Foundation
import TestKit

// An editor with tiles, pockets, cards and a file value, whose tiles `canvas draw` names by their labels, with the
// checkpoints; and the commands run on it as the app's command server runs them.

/// A title as the names below fold one: trimmed, and none when blank.
let fold: @Sendable (String) -> String? = { text in
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

/// An editor 800 × 600, its tiles named by their labels.
@MainActor func checkpointEditor(_ more: [any CanvasPlugin] = []) throws -> CanvasEditor {
    let names = Contributor(id: "names") { registrar in
        registrar.drawNames(name: { record, _ in record.typed(as: Tile.self).flatMap { fold($0.props.label) } },
                            namingProperty: { kind, _ in kind == Tile.kind ? "label" : nil },
                            isDerived: { _, _ in false }, fold: fold)
    }
    let editor = CanvasEditor(registry: try Registry(plugins: [DrawPlugin(), AutomationPlugin(), CheckpointsPlugin(), FixturesPlugin(), TilesPlugin(),
                                                               PocketsPlugin(), CardsPlugin(), LetterheadPlugin(), names] + more))
    editor.viewportDidResize(to: CGSize(width: 800, height: 600))
    return editor
}

/// A command, as the command line spells it, run on `editor` as the app's server runs it; `input` is its standard input.
@MainActor func run(_ line: [String], on editor: CanvasEditor, input: String = "") throws -> Result<JSON, RPCError> {
    let spec = try require(editor.registry.automationCommands.first { $0.name == line[0] })
    let params = try spec.params(from: Array(line.dropFirst()), standardInput: { input })
    return try awaitResult { () async -> Result<JSON, RPCError> in
        do throws(RPCError) {
            return .success(try await editor.registry.runAutomationCommand(spec.name, params: .object(params), editor: editor))
        } catch {
            return .failure(error)
        }
    }
}

/// Why a command that should fail did.
@MainActor func refusal(_ line: [String], on editor: CanvasEditor) throws -> RPCError {
    switch try run(line, on: editor) {
    case .success(let json): throw RanAnyway(result: json)
    case .failure(let error): return error
    }
}

struct RanAnyway: Error, CustomStringConvertible {
    let result: JSON
    var description: String { "the command should have failed, and said \(result.compactText)" }
}

/// `canvas draw -`, the script on standard input: an agent's step.
@MainActor func draw(_ script: String, on editor: CanvasEditor) throws {
    _ = try run(["draw", "-"], on: editor, input: script).get()
}

/// A new checkpoint's id.
@MainActor func checkpoint(_ name: String, on editor: CanvasEditor) throws -> String {
    try require(try run(["checkpoint", name], on: editor).get()["id"]?.stringValue)
}

/// The labels of the tiles on a board, in paint order.
@MainActor func labels(on board: BoardID = .root, in editor: CanvasEditor) -> [String] {
    editor.contents(of: board).shapes.compactMap { $0.typed(as: Tile.self)?.props.label }
}

/// The tile labelled `label` on the board shown.
@MainActor func tile(_ label: String, in editor: CanvasEditor) throws -> ShapeID {
    try require(editor.document.shapes.first { $0.typed(as: Tile.self)?.props.label == label }?.id)
}

/// A tile put on the board shown as the person would: a step of theirs.
@MainActor @discardableResult func place(_ label: String, at x: CGFloat, on editor: CanvasEditor) -> ShapeID {
    let record = ShapeRecord(Tile(CGRect(x: x, y: 0, width: 100, height: 60), label: label))
    editor.transact("Place") { $0.insert(record) }
    return record.id
}

/// A tool whose press does nothing: a press held, with no session.
@MainActor final class StillTool {}

extension StillTool: Tool {
    func pointerDown(_ pointer: Pointer, in editor: CanvasEditor) {}
}
