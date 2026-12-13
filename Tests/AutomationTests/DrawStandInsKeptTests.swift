import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Draw
import TestKit

// The stand-ins a board has already, as a later run goes on around them: one gives way where the script would be refused for it.

/// The harbor with a tile Far, 2,000 right of Hub, an arrow from Hub to it, drawn through a relay right of Hub, and the tiles of `more`.
@MainActor private func relayed(_ more: [(label: String, x: CGFloat, y: CGFloat)] = []) throws -> (editor: CanvasEditor, relay: ShapeRecord<Relay>) {
    let h = Harbor(), editor = try h.editor()
    editor.transact { transaction in
        for tile in [("Far", 2520, 150)] + more {
            var record = AnyShapeRecord(ShapeRecord(Tile(CGRect(x: tile.1, y: tile.2, width: 120, height: 80), label: tile.0)))
            record.meta[Open.self] = true
            transaction.insert(record)
        }
    }
    _ = try drawn(#"edge "Hub" -> "Far""#, on: editor)
    return (editor, try require(editor.relays().first))
}

@MainActor private func tile(_ label: String, _ editor: CanvasEditor) throws -> CGRect {
    try require(editor.document.shapes.lazy.compactMap { $0.typed(as: Tile.self) }.first { $0.props.label == label }).frame
}

@MainActor let drawStandInsKeptTests = Suite("draw: the stand-ins a board has, as a later run goes on", [
    test("a shape that can go nowhere else goes where a relay is, which lands again beside its own shape and says it moved, in one step of undo") {
        let (editor, before) = try relayed([("Post", 600, 1200)])
        let script = #"tile "New" left level with "Post" top level with "Hub""#
        let dry = try drawn(script, on: editor, ["--dry-run"])
        expectEqual(editor.relays().map(\.frame), [before.frame])
        let result = try drawn(script, on: editor)
        expectEqual(withoutIDs(rows(result)), withoutIDs(rows(dry)))
        expectEqual(rows(result).map { $0["did"] }, ["created", "moved"])
        expectEqual(rows(result).last?["kind"], "relay")
        expectEqual(messages(result), [])
        let new = try tile("New", editor), hub = try tile("Hub", editor), after = try require(editor.relays().first)
        expectEqual(new.origin, CGPoint(x: 600, y: 150), "where the script says")
        expectEqual(after.id, before.id)
        expectEqual(after.props.stands.map(\.shape), before.props.stands.map(\.shape))
        expect(!after.frame.intersects(new) && !after.frame.intersects(hub), "\(after.frame)")
        expectEqual(editor.linkNames(), ["Hub -> relay Far"])
        editor.undo()
        expectEqual(editor.relays().map(\.frame), [before.frame], "New and the move go together")
    },
    test("a shape that can go past a relay does, and the relay stays; one the script names, or may not change, is in the way as ever") {
        let (editor, before) = try relayed([("Post", 600, 1200)])
        let result = try drawn(#"tile "Next" right of "Hub""#, on: editor)
        expectEqual(rows(result).map { $0["did"] }, ["created"])
        expectEqual(editor.relays().map(\.frame), [before.frame])
        expect(try tile("Next", editor).minX > before.frame.maxX)

        editor.transact { $0.update(before.id) { $0.meta[Sealed.self] = true } }
        expectEqual(try refused(#"tile "New" left level with "Post" top level with "Hub""#, on: editor).reason, "unordered")
        expectEqual(editor.relays().map(\.frame), [before.frame])
    },
    test("a script refused for something else says what it did, and a relay stays") {
        let (editor, before) = try relayed([("Post", 800, 1200)])
        let error = try refused(#"tile "New" left level with "Post" top level with "Hub""#, on: editor)
        expectEqual(error.reason, "unordered")
        expect(error.message.contains("Dock"), error.message)
        expectEqual(editor.relays().map(\.frame), [before.frame])
    },
])
