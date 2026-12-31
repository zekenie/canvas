import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import ContextMenus
import CoreGraphics
import Foundation
import Geometry
import Mentions
import Prompts
import Selection
import TestKit
import TextEditing
import Titles

@MainActor private func arrow(_ h: EditorHarness, of page: ShapeID) throws -> ShapePart {
    try require(h.editor.shapeParts(of: page).first { $0.role == .connection })
}

/// A skill whose `SKILL.md`, saying `said`, stands beside `examples.md`.
@MainActor private func beside(_ said: String) throws -> (h: EditorHarness, skill: ShapeID, main: ShapeID, file: ShapeID) {
    let h = try promptHarness()
    let (skill, main) = h.skill(saying: said)
    let file = h.file("examples.md", "# Good ones\n\n## On main\n\nOne.\n", in: skill, at: CGPoint(x: 520, y: 40))
    h.editor.undoHistory.seal()
    return (h, skill, main, file)
}

@MainActor private func pills(_ page: TypedPage) throws -> [MentionAttachment] {
    let storage = try require(page.body.textStorage)
    var found: [MentionAttachment] = []
    storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
        if let pill = value as? MentionAttachment { found.append(pill) }
    }
    return found
}

/// One thing done to a skill with a missing link in it, then undone, done again and undone.
@MainActor private func takenBack(_ name: String, _ act: @MainActor (EditorHarness, _ main: ShapeID, _ file: ShapeID) throws -> Void) throws {
    let (h, _, main, file) = try beside("See [gone.md](gone.md), [examples.md](examples.md#on-main) and gone.md.\n")
    let was = h.editor.document.shapes, steps = h.editor.undoHistory.undoName
    try act(h, main, file)
    h.editor.undoHistory.seal()
    let became = h.editor.document.shapes
    expect(was != became, name)
    expectEqual(h.editor.undoHistory.undoName, name)
    h.editor.undo()
    expect(h.editor.document.shapes == was, "undone: \(name)")
    expectEqual(h.editor.undoHistory.undoName, steps)
    h.editor.redo()
    expect(h.editor.document.shapes == became, "done again: \(name)")
    h.editor.undo()
    expect(h.editor.document.shapes == was, "undone again: \(name)")
}

/// Presses the missing link's pill and picks from its menus.
@MainActor private func fix(_ choices: [String]) -> @MainActor (EditorHarness, ShapeID, ShapeID) throws -> Void {
    { h, main, _ in
        h.editor.selectedShapeIDs = [main]
        let pill = try require(h.editor.shapeParts(of: main).first { $0.title == "gone.md, missing" })
        pill.press(h.editor)
        for choice in choices { try require(h.editor.menuToPopUp?.menu).choose(choice) }
    }
}

@MainActor let pageEdgeTests = Suite("A page's links, whatever is done to them", [
    test("Of two links alike on two lines, ⌫ selects the one before the caret, and again takes it and its arrow out") {
        let (h, _, main, _) = try beside("[examples.md](examples.md)\n[examples.md](examples.md)\n")
        expectEqual(h.editor.shapeParts(of: main).filter { $0.role == .connection }.count, 2)
        let page = try TypedPage(h, main)
        try page.body.setSelectedRange(NSRange(location: NSMaxRange(try page.body.pill(at: 0)), length: 0))
        try page.body.deleteBackward(nil)
        expectEqual(try pills(page).map(\.isSelected), [true, false])
        try page.body.deleteBackward(nil)
        expectEqual(page.source, "\n[examples.md](examples.md)\n")
        expectEqual(try pills(page).map(\.isSelected), [false])
        h.editor.endEditing()
        expectEqual(h.editor.shapeParts(of: main).filter { $0.role == .connection }.count, 1)
    },
    test("⌫ on the arrow of a locked page takes nothing out, the page least of all") {
        let (h, _, main, _) = try beside("Read [examples.md](examples.md).\n")
        h.editor.transact { $0.update(main) { $0[Frozen.self] = true } }
        h.editor.undoHistory.seal()
        h.editor.selectedShapeIDs = [main]
        expect(h.editor.focusPart(try arrow(h, of: main).id, of: main))
        h.key(.delete)
        expect(h.editor.document[main] != nil, "the page stays")
        expectEqual(h.text(main), "Read [examples.md](examples.md).\n")
    },
    test("A press where a note lies over an arrow is the note's") {
        let (h, _, main, _) = try beside("Read [examples.md](examples.md).\n")
        h.editor.selectedShapeIDs = [main]
        let head = try arrow(h, of: main).rect
        h.editor.selectedShapeIDs = []
        let note = h.memo("Over it", at: CGPoint(x: head.midX - 60, y: head.midY - 60))
        h.click(at: CGPoint(x: head.midX - 6, y: head.midY))
        expectEqual(h.editor.selectedShapeIDs, [note])
    },
    test("Pointing at a pill lights its file, and a click goes to it") {
        let (h, _, main, file) = try beside("Read [examples.md](examples.md).\n")
        h.editor.selectedShapeIDs = [main]
        let pill = try require(h.editor.shapeParts(of: main).first { $0.title == "examples.md" })
        h.move(to: CGPoint(x: pill.rect.midX, y: pill.rect.midY))
        expectEqual(h.editor.hovered, file)
        h.click(at: CGPoint(x: pill.rect.midX, y: pill.rect.midY))
        expectEqual(h.editor.selectedShapeIDs, [file])
        h.editor.perform(.goBack)
        expectEqual(h.editor.selectedShapeIDs, [main])
    },
    test("A field emptied goes though its typing had paused before the page was left") {
        let h = try promptHarness()
        let (_, main) = h.skill(saying: "---\nname: a\ndescription: b\nmodel: opus\n---\nBody\n")
        h.editor.undoHistory.seal()
        let page = try TypedPage(h, main)
        let field = try page.text("model")
        page.window.makeFirstResponder(field)
        field.insertText("", replacementRange: NSRange(location: 0, length: 4))
        h.editor.undoHistory.seal()
        h.editor.endEditing()
        expectEqual(h.text(main), "---\nname: a\ndescription: b\n---\nBody\n")
        h.editor.undo()
        expect(h.text(main).contains("model: opus"), h.text(main))
    },
    test("With two headings alike, a link to the first follows it as it's renamed, and one to the second still goes to the second") {
        let (h, skill, main, _) = try beside("[a](notes.md#same) [b](notes.md#same-1)\n")
        let notes = h.file("notes.md", "## Same\n\n## Same\n", in: skill, at: CGPoint(x: 520, y: 400))
        h.editor.undoHistory.seal()
        h.write(notes, "## First\n\n## Same\n")
        expectEqual(h.text(main), "[a](notes.md#first) [b](notes.md#same)\n")
    },
    test("SKILL.md renamed from anywhere keeps its name; a name that's no path is put back, and a page's ending is given it") {
        let (h, _, main, file) = try beside("Read [examples.md](examples.md).\n")
        h.editor.transact("Rename") { $0.update(main) { $0[TitleProperty.self] = "main.md" } }
        expectEqual(h.page(main)?.path?.text, "SKILL.md")
        for name in ["../up.md", ".hidden", "a//b", nil] {
            h.editor.undoHistory.seal()
            h.editor.transact("Rename") { $0.update(file) { $0[TitleProperty.self] = name } }
            h.editor.undoHistory.seal()
            expectEqual(h.page(file)?.path?.text, "examples.md", "\(name ?? "nothing")")
        }
        h.editor.transact("Rename") { $0.update(file) { $0[TitleProperty.self] = "good ones" } }
        h.editor.undoHistory.seal()
        expectEqual(h.page(file)?.path?.text, "good ones.md")
        expectEqual(h.text(main), "Read [good ones.md](good%20ones.md).\n")
        expectEqual(h.links(main).map(\.target), [file])
    },
    test("Links follow a rename on a board that isn't shown, in the step that made it") {
        let (h, _, main, file) = try beside("Read [examples.md](examples.md).\n")
        let home = h.editor.board
        let pocket = ShapeRecord(Pocket(CGRect(x: 1200, y: 0, width: 200, height: 200)))
        h.editor.transact { $0.insert(pocket) }
        h.editor.showBoard(BoardID(owner: pocket.id))
        expect(h.editor.board != home)
        h.editor.transact(on: home, "Rename") { $0.update(inFile: file) { $0[TitleProperty.self] = "samples.md" } }
        expectEqual(h.editor.shape(inFile: main)?.typed(as: SkillFile.self)?.props.text, "Read [samples.md](samples.md).\n")
        h.editor.undo()
        expectEqual(h.editor.shape(inFile: main)?.typed(as: SkillFile.self)?.props.text, "Read [examples.md](examples.md).\n")
    },
    test("Words in other scripts and emoji before a link leave it whole through a rename and a removal") {
        let (h, _, main, file) = try beside("👩‍👩‍👧 اقرأ [examples.md](examples.md) قبل الكتابة 🎉 examples.md\n")
        h.rename(file, "أمثلة.md")
        expectEqual(h.text(main), "👩‍👩‍👧 اقرأ [أمثلة.md](أمثلة.md) قبل الكتابة 🎉 أمثلة.md\n")
        h.editor.selectedShapeIDs = [main]
        expect(h.editor.focusPart(try arrow(h, of: main).id, of: main))
        h.key(.delete)
        expectEqual(h.text(main), "👩‍👩‍👧 اقرأ قبل الكتابة 🎉\n")
    },
    test("The page deleted under an open list takes the list with it, and picking does nothing") {
        let (h, _, _, file) = try beside("Hi\n")
        let page = try TypedPage(h, file)
        page.type(" @")
        let body = try page.body
        expect(body.caretListWindow != nil)
        h.editor.transact { $0.delete([file]) }
        page.editing.view.removeFromSuperview()
        expect(body.caretListWindow == nil)
    },
    test("A missing link clicked while its page is typed in offers its fixes there") {
        let (h, _, main, _) = try beside("Read [gone.md](gone.md) first.\n")
        let rect = try require(h.editor.shapeParts(of: main).first { $0.title == "gone.md, missing" }?.rect)
        let page = try TypedPage(h, main)
        let body = try page.body
        let frame = try require(h.editor.shapeContext.frame(of: main))
        let point = CGPoint(x: rect.midX - frame.minX, y: rect.midY - frame.minY)
        let event = try require(NSEvent.mouseEvent(with: .leftMouseDown, location: page.editing.view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                                                   windowNumber: page.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        body.mouseDown(with: event)
        let menu = try require(h.editor.menuToPopUp?.menu)
        expectEqual(menu.items.map(\.title), ["Make This File", "Pick Another…", "Remove Link"])
        try menu.choose("Remove Link")
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        expectEqual(page.source, "Read first.\n")
        expectEqual(try page.body.source, "Read first.")
        page.type("X")
        expect(page.source.contains("X"))
        h.editor.endEditing()
    },
    test("Lines that only pull are moved to a file with a name of its own, not the marker's") {
        let h = try promptHarness()
        let (_, main) = h.skill(saying: "# Commit\n\n<!--pull:q7-->\n")
        let page = try TypedPage(h, main)
        try page.body.setSelectedRange(NSRange(location: (page.body.string as NSString).length - 2, length: 2))
        h.editor.perform(CanvasCommand("move-to-new-file"))
        expectEqual(h.text(main), "# Commit\n\n[notes.md](notes.md)\n")
    },
    test("An arrow's page offers Remove Link in its menu while the arrow has the keys") {
        let (h, _, main, _) = try beside("Read [examples.md](examples.md).\n")
        expect(!h.items(main).contains("Remove Link"))
        expect(h.editor.focusPart(try arrow(h, of: main).id, of: main))
        expect(h.editor.menuForSelection(omitting: [.showContextMenu])?.outline.contains("Remove Link") == true)
    },
    test("Each thing done to a link is one step: Undo leaves the board as it was, Redo as it became") {
        try takenBack("Make File", fix(["Make This File"]))
        try takenBack("Change Link", fix(["Pick Another…", "examples.md"]))
        try takenBack("Remove Link", fix(["Remove Link"]))
        try takenBack("Remove Link") { h, main, _ in
            h.editor.selectedShapeIDs = [main]
            expect(h.editor.focusPart(try arrow(h, of: main).id, of: main))
            h.key(.delete)
        }
        try takenBack("Rename") { h, _, file in h.editor.transact("Rename") { $0.update(file) { $0[TitleProperty.self] = "notes/good ones.md" } } }
        try takenBack("Turn into Note") { h, _, file in
            h.editor.selectedShapeIDs = [file]
            h.editor.perform(CanvasCommand("turn-file-into-note"))
        }
        try takenBack("Delete") { h, main, file in
            h.editor.transact("Delete") { $0.delete([file]) }
            expectEqual(h.links(main).compactMap(\.target), [])
        }
    },
    test("A locked page's missing link offers nothing, and its lines, its links and its place stay") {
        let (h, _, main, file) = try beside("See [gone.md](gone.md) and [examples.md](examples.md).\n")
        h.editor.transact { $0.update(main) { $0[Frozen.self] = true } }
        h.editor.undoHistory.seal()
        h.editor.selectedShapeIDs = [main]
        h.editor.shapeParts(of: main).first { $0.title == "gone.md, missing" }?.press(h.editor)
        expect(h.editor.menuToPopUp == nil)
        for item in ["Edit", "Turn into Note", "Remove Link"] { expect(!h.items(main).contains(item), item) }
        h.editor.transact("Rename") { $0.update(file) { $0[TitleProperty.self] = "tones.md" } }
        expectEqual(h.text(main), "See [gone.md](gone.md) and [examples.md](examples.md).\n")
        expectEqual(h.links(main).map(\.target), [nil, file], "what it's locked as is what it says")
    },
    test("A page copied to another skill goes to that skill's file of the name, and the first's stays its own") {
        let (h, _, main, file) = try beside("Read [examples.md](examples.md).\n")
        let other = h.skill("review", at: CGRect(x: 0, y: 700, width: 520, height: 400))
        let its = h.file("examples.md", "Others.\n", in: other, at: CGPoint(x: 520, y: 740))
        let copy = h.editor.transact { transaction in
            var record = ShapeRecord(h.page(main)!.props)
            record[TitleProperty.self] = "SKILL.md"
            transaction.insert(record)
            return record.id
        }
        h.editor.put([copy], in: other)
        expectEqual(h.links(copy).map(\.target), [its])
        expectEqual(h.links(main).map(\.target), [file])
    },
    test("What an agent renames is followed in its step, and Undo puts both back") {
        let (h, _, main, file) = try beside("Read [examples.md](examples.md).\n")
        h.editor.transact("Rename") { transaction in
            transaction.byAgent = true
            transaction.update(file) { $0[TitleProperty.self] = "tones" }
        }
        h.editor.undoHistory.seal()
        expectEqual(h.text(main), "Read [tones.md](tones.md).\n")
        h.editor.undo()
        expectEqual(h.text(main), "Read [examples.md](examples.md).\n")
        expectEqual(h.page(file)?.path?.text, "examples.md")
    },
    test("A key in a skill of forty long pages costs what its own page does") {
        let h = try promptHarness()
        let (skill, main) = h.skill(saying: "Read [p0.md](p0.md).\n")
        for index in 0..<40 {
            h.file("p\(index).md", (0..<300).map { "Line \($0) of \(index)." + ($0 % 100 == 0 ? " See [p\((index + 1) % 40).md](p\((index + 1) % 40).md)." : "") }.joined(separator: "\n"),
                   in: skill, at: CGPoint(x: 600 + CGFloat(index % 8) * 440, y: 40 + CGFloat(index / 8) * 400))
        }
        _ = renderBitmap(h.editor, size: CGSize(width: 1000, height: 800))
        let page = try TypedPage(h, main)
        page.type("x")
        let spent = threadCPUTime {
            for _ in 0..<5 {
                page.type("y")
                _ = renderBitmap(h.editor, size: CGSize(width: 1000, height: 800))
            }
        } / 5
        // A debug build's; with every page read again at each key it was twice this.
        expect(spent < .milliseconds(50), "\(spent)")
        h.editor.endEditing()
    },
])
