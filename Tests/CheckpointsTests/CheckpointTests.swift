@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import TestKit

// `canvas checkpoint`, `canvas checkpoints` and `canvas rewind`, run as the app's command server runs them.

@MainActor let checkpointTests = Suite("checkpoint and checkpoints", [
    test("checkpoint answers an id and its name; checkpoints lists them newest first, with what a rewind to each would change") {
        let editor = try checkpointEditor()
        let first = try run(["checkpoint", "Draw the hub"], on: editor).get()
        let hub = try require(first["id"]?.stringValue)
        expectEqual(first["name"], "Draw the hub")
        expectEqual(first["kept"], 1)
        expect(first["dropped"] == nil, "none let go")
        try draw(#"tile "Hub""#, on: editor)
        let rim = try checkpoint("Draw the rim", on: editor)
        try draw(#"tile "East" right of "Hub""#, on: editor)
        try draw(#"tile "West" left of "Hub""#, on: editor)
        let listed = try run(["checkpoints"], on: editor).get()["checkpoints"]?.arrayValue ?? []
        expectEqual(listed.map { $0["id"]?.stringValue }, [rim, hub])
        expectEqual(listed.map { $0["name"] }, ["Draw the rim", "Draw the hub"])
        expectEqual(listed.map { $0["changes"] }, [2, 3])
        expectEqual(listed.map { $0["byPerson"] }, [0, 0])
        expect(listed.allSatisfy { ($0["made"]?.stringValue ?? "").hasSuffix("Z") }, "when, in ISO 8601: \(listed)")
        expect(hub != rim)
    },
    test("one with no name has none; making one changes nothing and is no step") {
        let editor = try checkpointEditor()
        try draw(#"tile "Hub""#, on: editor)
        let before = editor.file
        let made = try run(["checkpoint"], on: editor).get()
        expect(made["name"] == nil, "no name: \(made)")
        expectEqual(editor.file, before)
        expectEqual(editor.undoHistory.undoName, "Draw", "the newest step is still the draw")
        let listed = try run(["checkpoints"], on: editor).get()["checkpoints"]?.arrayValue ?? []
        expectEqual(listed.map { $0["changes"] }, [0], "the file is as it was")
    },
    test("the newest 50 are kept: the 51st lets the oldest go and says which, and a rewind to it then finds none") {
        let editor = try checkpointEditor()
        let oldest = try checkpoint("0", on: editor)
        for index in 1..<50 { _ = try checkpoint("\(index)", on: editor) }
        let fiftyFirst = try run(["checkpoint", "50"], on: editor).get()
        expectEqual(fiftyFirst["kept"], 50)
        expectEqual(fiftyFirst["dropped"], .string(oldest))
        expectEqual(try run(["checkpoints"], on: editor).get()["checkpoints"]?.arrayValue?.count, 50)
        expectEqual(try refusal(["rewind", oldest], on: editor).reason, "unknown_checkpoint")
    },
])

@MainActor let rewindTests = Suite("rewind", [
    test("it puts the whole file back as the checkpoint has it, every board and the file's values, as one step, Rewind, which undo takes back") {
        let editor = try checkpointEditor()
        let hub = place("Hub", at: 0, on: editor)
        let pocket = ShapeRecord(Pocket(CGRect(x: 0, y: 300, width: 100, height: 100)))
        let inner = ShapeRecord(Tile(CGRect(x: 10, y: 10, width: 100, height: 60), label: "Inner"))
        editor.transact { $0.insert(AnyShapeRecord(pocket), contents: [pocket.id: CanvasDocument(shapes: [AnyShapeRecord(inner)])]) }
        let then = editor.file
        let id = try checkpoint("Tidy up", on: editor)
        try draw(#"tile "East" right of "Hub""#, on: editor)
        editor.transact("Draw") { tx in
            tx.byAgent = true
            tx.update(hub, as: Tile.self) { $0.frame.origin.x = 40 }
            tx.setFileValue(Letterhead.self, to: "Acme")
        }
        editor.transact(on: BoardID(owner: pocket.id), "Draw") { tx in
            tx.byAgent = true
            tx.delete([inner.id])
        }
        let after = editor.file
        let rewound = try run(["rewind", id], on: editor).get()
        expectEqual(rewound, ["rewound": ["id": .string(id), "name": "Tidy up"], "removed": 1, "restored": 1, "reverted": 1,
                              "board": ["shows": "root", "showsPath": ["root"]]])
        expectEqual(editor.file, then)
        expectEqual(editor.undoHistory.undoName, "Rewind")
        let undone = try run(["undo"], on: editor).get()
        expectEqual(undone["undid"], ["name": "Rewind", "byAgent": true])
        expectEqual(editor.file, after, "one undo takes the whole rewind back")
        expectEqual(try run(["checkpoints"], on: editor).get()["checkpoints"]?.arrayValue?.count, 1, "the checkpoint stays")
    },
    test("what came from outside the file since is nobody's to take back: a rewind leaves it, and says none of it was the person's") {
        let editor = try checkpointEditor()
        let hub = place("Hub", at: 0, on: editor)
        let id = try checkpoint("Before", on: editor)
        try draw(#"tile "East" right of "Hub""#, on: editor)
        editor.fromOutside {
            editor.transact {
                $0.update(hub, as: Tile.self) { $0.frame.origin.y = 300 }
                $0.insert(ShapeRecord(Tile(CGRect(x: 600, y: 0, width: 100, height: 60), label: "Meeting")))
            }
        }
        let rewound = try run(["rewind", id], on: editor).get()
        expectEqual([rewound["removed"], rewound["restored"], rewound["reverted"]], [1, 0, 0])
        expectEqual(labels(in: editor).sorted(), ["Hub", "Meeting"])
        expectEqual(editor.document[hub]?.box?.minY, 300)
    },
    test("a dry run says the same and changes nothing") {
        let editor = try checkpointEditor()
        let id = try checkpoint("Draw", on: editor)
        try draw(#"tile "Hub""#, on: editor)
        let now = editor.file
        let said = try run(["rewind", id, "--dry-run"], on: editor).get()
        expectEqual(said["removed"], 1)
        expectEqual(said["dryRun"], true)
        expectEqual(editor.file, now)
        expectEqual(editor.undoHistory.undoName, "Draw")
    },
    test("what a rewind took back is a rewind away: a checkpoint made after the attempt brings it back") {
        let editor = try checkpointEditor()
        let first = try checkpoint("Draw the hub", on: editor)
        try draw(#"tile "East""#, on: editor)
        let second = try checkpoint("Not like that: west", on: editor)
        _ = try run(["rewind", first], on: editor).get()
        expectEqual(labels(in: editor), [])
        try draw(#"tile "West""#, on: editor)
        _ = try run(["rewind", second], on: editor).get()
        expectEqual(labels(in: editor), ["East"], "a rewind is an agent's change: it holds no later rewind back")
    },
    test("to where the file is now, it changes nothing and opens no step") {
        let editor = try checkpointEditor()
        let id = try checkpoint("Nothing", on: editor)
        let said = try run(["rewind", id], on: editor).get()
        expectEqual([said["removed"], said["restored"], said["reverted"]], [0, 0, 0])
        expect(!editor.canUndo)
    },
    test("a shape the person changed since that it would take back refuses it, naming the shape; --force takes theirs back too") {
        let editor = try checkpointEditor()
        let hub = place("Hub", at: 0, on: editor)
        let then = editor.file
        let id = try checkpoint("Draw east", on: editor)
        try draw(#"tile "East" right of "Hub""#, on: editor)
        editor.transact("Move") { $0.update(hub, as: Tile.self) { $0.frame.origin.y = 200 } }
        let now = editor.file
        let refused = try refusal(["rewind", id], on: editor)
        expectEqual(refused.reason, "changed_since")
        expect(refused.message.contains(#"a shape ("Hub")"#), refused.message)
        expectEqual(refused.data?["shapes"], [["id": .string(hub.description), "title": "Hub"]])
        expectEqual(editor.file, now, "nothing changed")
        let listed = try run(["checkpoints"], on: editor).get()["checkpoints"]?.arrayValue ?? []
        expectEqual(listed.first?["byPerson"], 1)
        expectEqual(try refusal(["rewind", id, "--dry-run"], on: editor).reason, "changed_since", "a dry run says so too")
        let forced = try run(["rewind", id, "--force"], on: editor).get()
        expectEqual([forced["removed"], forced["reverted"]], [1, 1])
        expectEqual(editor.file, then)
    },
    test("what the person did to a shape an agent made since holds nothing back: it goes with the rewind") {
        let editor = try checkpointEditor()
        let id = try checkpoint("Draw east", on: editor)
        try draw(#"tile "East""#, on: editor)
        let east = try tile("East", in: editor)
        editor.transact("Move") { $0.update(east, as: Tile.self) { $0.frame.origin.y = 200 } }
        let rewound = try run(["rewind", id], on: editor).get()
        expectEqual(rewound["removed"], 1)
        expectEqual(labels(in: editor), [])
    },
    test("a shape the person made since holds it back; one of theirs that's gone again (their ⌘Z) doesn't") {
        let editor = try checkpointEditor()
        let id = try checkpoint("Draw east", on: editor)
        try draw(#"tile "East""#, on: editor)
        place("Mine", at: 300, on: editor)
        let refused = try refusal(["rewind", id], on: editor)
        expect(refused.message.contains(#""Mine""#), refused.message)
        editor.undo()
        expectEqual(labels(in: editor), ["East"])
        _ = try run(["rewind", id], on: editor).get()
        expectEqual(labels(in: editor), [])
    },
    test("the person's ⌘Z or ⇧⌘Z of an agent's step is the agent's change still: it holds nothing back") {
        let editor = try checkpointEditor()
        let hub = place("Hub", at: 0, on: editor)
        let then = editor.file
        let id = try checkpoint("Move the hub", on: editor)
        @MainActor func agentMoves(to x: CGFloat) {
            editor.transact("Draw") { tx in
                tx.byAgent = true
                tx.update(hub, as: Tile.self) { $0.frame.origin.x = x }
            }
        }
        agentMoves(to: 200)
        editor.undo()
        editor.redo()
        editor.undo()
        agentMoves(to: 300)
        let rewound = try run(["rewind", id], on: editor).get()
        expectEqual(rewound["reverted"], 1)
        expectEqual(editor.file, then)
        expect(editor.file.record(hub) != nil)
    },
    test("a value of the file's the person set since holds it back too, by its key") {
        let editor = try checkpointEditor()
        let id = try checkpoint("Draw east", on: editor)
        try draw(#"tile "East""#, on: editor)
        editor.transact("Head") { $0.setFileValue(Letterhead.self, to: "Acme") }
        let refused = try refusal(["rewind", id], on: editor)
        expectEqual(refused.reason, "changed_since")
        expect(refused.message.contains("the file's letterhead"), refused.message)
        expectEqual(refused.data?["fileValues"], ["letterhead"])
    },
    test("an id the file has no checkpoint by is refused") {
        let editor = try checkpointEditor()
        _ = try checkpoint("One", on: editor)
        let refused = try refusal(["rewind", "000000"], on: editor)
        expectEqual(refused.reason, "unknown_checkpoint")
    },
    test("it waits for a press held and for someone typing, rather than cut them off") {
        let still = Contributor(id: "still") { $0.tool(ToolDescriptor(id: "still", label: "Still", systemImage: "hand.raised")) { _ in StillTool() } }
        let h = try EditorHarness { _ in try checkpointEditor([still]) }
        let id = try checkpoint("Draw", on: h.editor)
        try draw(#"tile "Hub""#, on: h.editor)
        h.editor.setTool("still")
        h.press(at: CGPoint(x: 10, y: 10))
        expectEqual(try refusal(["rewind", id], on: h.editor).reason, "busy")
        h.release()
        let card = ShapeRecord(Card(CGRect(x: 0, y: 200, width: 100, height: 60)))
        h.editor.transact { tx in
            tx.byAgent = true
            tx.insert(card)
        }
        expect(h.editor.beginEditing(card.id))
        let typing = try refusal(["rewind", id], on: h.editor)
        expectEqual(typing.reason, "busy")
        expectEqual(typing.message, "someone is typing on this board")
        h.editor.endEditing()
        _ = try run(["rewind", id], on: h.editor).get()
        expectEqual(labels(in: h.editor), [])
    },
    test("without the board the window shows (a subboard made since), the window goes up to the deepest board it has") {
        let editor = try checkpointEditor()
        let id = try checkpoint("Draw a pocket", on: editor)
        let pocket = ShapeRecord(Pocket(CGRect(x: 0, y: 300, width: 100, height: 100)))
        let inner = ShapeRecord(Tile(CGRect(x: 10, y: 10, width: 100, height: 60), label: "Inner"))
        editor.transact("Draw") { tx in
            tx.byAgent = true
            tx.insert(AnyShapeRecord(pocket), contents: [pocket.id: CanvasDocument(shapes: [AnyShapeRecord(inner)])])
        }
        expect(editor.showBoard(BoardID(owner: pocket.id)))
        let rewound = try run(["rewind", id], on: editor).get()
        expectEqual(rewound["board"], ["shows": "root", "showsPath": ["root"]])
        expectEqual(rewound["removed"], 2, "the pocket, and the tile on its board")
        expectEqual(editor.board, .root)
        expect(editor.file.record(inner.id) == nil)
    },
])
