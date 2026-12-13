import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Draw
import TestKit

// The stand-ins a board has already, as a later run goes on around them: one gives way where the script would be refused for it, and goes along with
// the shape it is beside where the script moves that.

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
    test("a shape the script moves takes the relay only its arrows go to along, as far as it went, and the way back; drawn again nothing moves") {
        let (editor, before) = try relayed([("Post", 600, 1200)]), hub = try tile("Hub", editor)
        let script = #"tile "Hub" below "Post" (gap: 100)"#, result = try drawn(script, on: editor)
        let there = try tile("Hub", editor), by = CGPoint(x: there.minX - hub.minX, y: there.minY - hub.minY)
        expect(by != .zero)
        expectEqual(editor.relays().map(\.frame), [before.frame.offsetBy(dx: by.x, dy: by.y)])
        expectEqual(rows(result).map { $0["did"] }, ["moved", "moved"])
        expectEqual(rows(result).map { $0["kind"] }, ["tile", "relay"])
        expectEqual(messages(result), [])
        expectEqual(rows(try drawn(script, on: editor)).map { $0["did"] }, ["unchanged"])
        // Only its title written, or another shape moved: the relay is where it was.
        _ = try drawn("tile \"Hub\"\ntile \"Post\" above \"Gate\" (gap: 300)", on: editor)
        expectEqual(editor.relays().map(\.frame), [before.frame.offsetBy(dx: by.x, dy: by.y)])
        editor.undo()
        editor.undo()
        expectEqual(editor.relays().map(\.frame), [before.frame])
    },
    test("a relay another shape's arrow goes into stays where it is") {
        let (editor, before) = try relayed([("Post", 600, 1200), ("Low", 400, 900)])
        _ = try drawn(#"edge "Low" -> "Far" via: relay share: true"#, on: editor)
        expectEqual(editor.relays().count, 1)
        expectEqual(rows(try drawn(#"tile "Hub" below "Post" (gap: 100)"#, on: editor)).map { $0["did"] }, ["moved"])
        expectEqual(editor.relays().map(\.frame), [before.frame])
    },
    test("where a relay has no room as far as its shape went, it lands again beside it") {
        // Hub goes to (400, 1300), so the relay would be where Wall is.
        let (editor, before) = try relayed([("Post", 400, 1120), ("Wall", 600, 1300)])
        let result = try drawn(#"tile "Hub" below "Post" (gap: 100)"#, on: editor)
        let hub = try tile("Hub", editor), wall = try tile("Wall", editor), relay = try require(editor.relays().first)
        expectEqual(hub.origin, CGPoint(x: 400, y: 1300))
        expectEqual(rows(result).map { $0["did"] }, ["moved", "moved"])
        expectEqual(relay.id, before.id)
        expect(!relay.frame.intersects(wall) && !relay.frame.intersects(hub), "\(relay.frame)")
        expect(abs(relay.frame.midY - hub.midY) < 300 && abs(relay.frame.midX - hub.midX) < 500, "beside Hub: \(relay.frame)")
    },
    test("a shape that comes to rest where it was leaves its relay there, in the way of the script's others") {
        let (editor, before) = try relayed()
        _ = try drawn(#"tile "Hub" left of "Dock" (gap: 280)"#, on: editor)
        let result = try drawn("tile \"Hub\" left of \"Dock\" (gap: 280)\ntile \"Next\" right of \"Hub\"", on: editor)
        expectEqual(rows(result).map { $0["did"] }, ["unchanged", "created"])
        expectEqual(editor.relays().map(\.frame), [before.frame])
        expect(!(try tile("Next", editor)).intersects(before.frame))
    },
])
