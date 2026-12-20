@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import TestKit

// `canvas undo` and `canvas redo`: the app's Undo and Redo, run for an agent, as the app's command server runs them.

@MainActor let undoCommandTests = Suite("undo and redo", [
    test("undo takes back the newest step, a draw, and says its name, that an agent made it, where the window is and what's left; redo puts it back") {
        let editor = try drawEditor()
        _ = try drawn(#"tile "Hub""#, on: editor)
        _ = try drawn(#"tile "East" right of "Hub""#, on: editor)
        let undone = try run(["undo"], on: editor).get()
        expectEqual(undone, ["undid": ["name": "Draw", "byAgent": true], "board": ["shows": "root", "showsPath": ["root"]],
                             "canUndo": true, "canRedo": true])
        expectEqual(labels(on: .root, in: editor), ["Hub"])
        let redone = try run(["redo"], on: editor).get()
        expectEqual(redone["redid"], ["name": "Draw", "byAgent": true])
        expectEqual(redone["canRedo"], false)
        expectEqual(labels(on: .root, in: editor), ["Hub", "East"])
    },
    test("the history is the person's too: their step, the newest, is the one taken back, and it says so") {
        let editor = try drawEditor()
        _ = try drawn(#"tile "Hub""#, on: editor)
        let hub = try require(shape("Hub", in: editor))
        editor.transact("Move") { $0.update(hub.id, as: Tile.self) { $0.frame.origin.x += 40 } }
        expectEqual(try run(["undo"], on: editor).get()["undid"], ["name": "Move", "byAgent": false])
        expectEqual(try run(["undo"], on: editor).get()["undid"], ["name": "Draw", "byAgent": true])
        expectEqual(try run(["redo"], on: editor).get()["redid"], ["name": "Draw", "byAgent": true])
    },
    test("with nothing to undo or redo, each says so") {
        let editor = try drawEditor()
        guard case .failure(let none) = try run(["undo"], on: editor) else { return expect(false, "it undid nothing") }
        expectEqual(none.reason, "nothing_to_undo")
        _ = try drawn(#"tile "Hub""#, on: editor)
        guard case .failure(let nothing) = try run(["redo"], on: editor) else { return expect(false, "it redid nothing") }
        expectEqual(nothing.reason, "nothing_to_redo")
    },
    test("an undo or a redo an agent runs commits as an agent's") {
        let log = AgentLog()
        let editor = try drawEditor([Contributor(id: "agents") { $0.service { _ in log } }])
        _ = try drawn(#"tile "Hub""#, on: editor)
        _ = try run(["undo"], on: editor).get()
        _ = try run(["redo"], on: editor).get()
        expectEqual(log.commits, [true, true, true])
    },
    test("a step made on another board shows that board first, as ⌘Z does, and board says so") {
        let n = Nest(), editor = try n.editor()
        _ = try drawn(#"tile "Inside" in "P""#, on: editor)
        expectEqual(editor.board, .root, "the draw left the window where it was")
        let undone = try run(["undo"], on: editor).get()
        expectEqual(undone["board"], ["shows": .string(n.p.description), "showsPath": ["root", .string(n.p.description)]])
        expectEqual(editor.board, BoardID(owner: n.p))
        expect(!labels(on: BoardID(owner: n.p), in: editor).contains("Inside"))
    },
    test("it waits for a press held and for someone typing, rather than cut them off") {
        let still = Contributor(id: "still") { $0.tool(ToolDescriptor(id: "still", label: "Still", systemImage: "hand.raised")) { _ in StillTool() } }
        let h = try EditorHarness { _ in try drawEditor([still]) }
        _ = try drawn(#"tile "Hub""#, on: h.editor)
        h.editor.setTool("still")
        h.press(at: CGPoint(x: 10, y: 10))
        guard case .failure(let pressing) = try run(["undo"], on: h.editor) else { return expect(false, "it undid mid-press") }
        expectEqual(pressing.reason, "busy")
        h.release()
        let card = ShapeRecord(Card(CGRect(x: 0, y: 200, width: 100, height: 60)))
        h.editor.transact("Card") { $0.insert(card) }
        expect(h.editor.beginEditing(card.id))
        guard case .failure(let typing) = try run(["undo"], on: h.editor) else { return expect(false, "it undid mid-typing") }
        expectEqual(typing.reason, "busy")
        expectEqual(typing.message, "someone is typing on this board")
        expectEqual(h.editor.editingShapeID, card.id, "still typing")
        h.editor.endEditing()
        expectEqual(try run(["undo"], on: h.editor).get()["undid"], ["name": "Card", "byAgent": false])
    },
])
