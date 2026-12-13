import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasUI
import Foundation
import TestKit

// A run says, in one warning, the arrows it drew that run over a shape that isn't one of their ends, as the shipped list draws them:
// notes in a row, and a key from one table to another past the table between.

private func warnings(_ output: String) throws -> [String] {
    try (JSON(text: output)["warnings"]?.arrayValue ?? []).compactMap { $0["message"]?.stringValue }
}

@MainActor let drawLinesShippedTests = Suite("draw: lines over shapes, in the shipped list", [
    test("an arrow past a note, and a key past a table, are said once the run has committed, and a dry run says the same") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        try configureBoards(pasteboard: pasteboard)
        let board = newBoard()
        defer { board.close() }
        let server = try startCommandServer(boards: [board], frontmost: board)
        defer { server.stop() }
        let notes = """
        sticky-note "A"
        sticky-note "B" right of "A"
        sticky-note "C" right of "B"
        edge "A" -> "C"
        """
        let dry = try canvas(server, ["draw", "--dry-run", notes])
        let made = try canvas(server, ["draw", notes])
        expectEqual(made.status, 0, made.error)
        let said = "1 arrow runs over a shape that isn't its end: \"A\" -> \"C\" over \"B\" — move a shape, or write bend: or via: reference"
        expectEqual(try warnings(made.output), [said])
        expectEqual(try warnings(dry.output), [said])
        expectEqual(try warnings(try canvas(server, ["draw", notes]).output), [], "said once")
        let tables = """
        table "agents" columns: "id uuid pk"
        table "goals" right of "agents" (gap: wide) columns: "id uuid pk\\ntitle text"
        table "runs" right of "goals" (gap: wide) columns: "agent_id uuid → agents.id"
        """
        let keyed = try canvas(server, ["draw", tables])
        expectEqual(keyed.status, 0, keyed.error)
        let said2 = try warnings(keyed.output)
        expect(said2.first?.contains("\"runs\".agent_id -> \"agents\".id over \"goals\"") == true, "\(said2)")
    },
])
