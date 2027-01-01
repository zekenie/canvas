import Adornments
import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import Clipboard
import Constraints
import Draw
import Foundation
import Frames
import Geometry
import Inboxes
import Keyboard
import LanguageModels
import Locking
import Mentions
import Prompts
import Selection
import ShippedTesting
import SlashCommands
import StickyNotes
import Subboards
import TableOfContents
import TestKit
import Titles

// An inbox on the shipped list: notes put in it by its keys and by a double-click, dropped in, reordered and taken out, with titles' pills
// clear of each other, and what a prompt keeps of its own there. An empty inbox at (100, 100), 300 × 110; a note in it 260 wide.

@MainActor private func harness() -> EditorHarness {
    let h = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, pasteboard: NSPasteboard.withUniqueName(), model: ScriptedLanguageModel()) }
    h.editor.viewportDidResize(to: CGSize(width: 1600, height: 1000))
    return h
}

extension EditorHarness {
    @MainActor fileprivate func inbox(titled title: String? = nil, at origin: CGPoint = CGPoint(x: 100, y: 100)) -> ShapeID {
        var inbox = ShapeRecord(Inbox(frame: CGRect(origin: origin, size: Inbox.emptySize)))
        inbox[TitleProperty.self] = title
        editor.transact { $0.insert(inbox) }
        return inbox.id
    }
    @MainActor fileprivate func note(_ text: String, titled title: String? = nil, at origin: CGPoint = CGPoint(x: 900, y: 900)) -> ShapeID {
        var note = ShapeRecord(StickyNote(frame: CGRect(origin: origin, size: CGSize(width: 260, height: 52)), text: MentionText(plain: text), givenHeight: 52))
        note[TitleProperty.self] = title
        editor.transact { $0.insert(note) }
        return note.id
    }
    /// A sticky of a size, given a height or not, somewhere clear of the inbox.
    @MainActor fileprivate func sticky(_ text: String, _ size: CGSize, given height: CGFloat?, titled title: String? = nil, at origin: CGPoint = CGPoint(x: 900, y: 500)) -> ShapeID {
        var note = ShapeRecord(StickyNote(frame: CGRect(origin: origin, size: size), text: MentionText(plain: text), givenHeight: height))
        note[TitleProperty.self] = title
        let record = editor.registry.derived(AnyShapeRecord(note))
        editor.transact { $0.insert(record) }
        return record.id
    }
    /// Drags a shape by its middle to the top of the inbox at (100, 100).
    @MainActor fileprivate func dragIn(_ id: ShapeID) {
        let from = frame(id)!, start = CGPoint(x: from.midX, y: from.midY)
        press(at: start)
        drag(to: CGPoint(x: 500, y: 300))
        drag(to: CGPoint(x: 250, y: 130))
        release()
    }
    @MainActor fileprivate func frame(at rect: CGRect) -> ShapeID {
        let frame = ShapeRecord(Frame(frame: rect))
        editor.transact { $0.insert(frame) }
        return frame.id
    }
    @MainActor fileprivate func line(_ inbox: ShapeID) -> [ShapeID] { editor.shapeContext.line(in: inbox)?.ids ?? [] }
    @MainActor fileprivate func frame(_ id: ShapeID) -> CGRect? { editor.shapeContext.frame(of: id) }
    @MainActor fileprivate func titles(_ inbox: ShapeID) -> [String?] { line(inbox).map { editor.document[$0]?[TitleProperty.self] } }
    @MainActor fileprivate func id(_ title: String) -> ShapeID? { editor.document.shapes.first { $0[TitleProperty.self] == title }?.id }
    @discardableResult @MainActor fileprivate func draw(_ script: String) throws -> JSON {
        switch drawInProcess(script, on: editor) {
        case .success(let answer): return answer
        case .failure(let error):
            expect(false, "\(error.message) \(error.hint ?? "")")
            throw RequireFailed()
        }
    }
}

@MainActor let inboxShippedTests = Suite("Inbox, as shipped", [
    test("command-return with it selected puts a note first in it, as wide as the column and a line tall, to type in; again with that note selected, another over it") {
        let h = harness(), inbox = h.inbox()
        h.editor.selection = inbox
        expectEqual(h.editor.menuTitle(of: .insertInside), "New Note in Inbox")
        expect(h.key(Chord(.return, .command)))
        let first = try require(h.line(inbox).first)
        expectEqual(h.frame(first), CGRect(x: 120, y: 128, width: 260, height: 52))
        expectEqual(h.editor.editingShapeID, first)
        h.editor.transact { $0.update(first, as: StickyNote.self) { $0.props.text = "First" } }
        h.editor.endEditing()
        expectEqual(h.editor.selection, first)
        expect(h.key(Chord(.return, .command)))
        expectEqual(h.line(inbox).count, 2)
        expectEqual(h.line(inbox).last, first)
        expectEqual(h.frame(first)?.minY, 196)
        h.editor.endEditing()
        expectEqual(h.line(inbox), [first], "left empty, it's gone")
        expectEqual(h.frame(first)?.minY, 128)
        expectEqual(h.frame(inbox)?.height, 130)
    },
    test("shift-return puts one right under the note selected, in the column") {
        let h = harness(), inbox = h.inbox(), low = h.note("Low"), high = h.note("High")
        h.editor.put([low], in: inbox)
        h.editor.put([high], in: inbox)
        h.editor.selection = high
        expect(h.key(Chord(.return, .shift)))
        expectEqual(h.line(inbox).count, 3)
        expectEqual([h.line(inbox)[0], h.line(inbox)[2]], [high, low])
        expectEqual(h.frame(h.line(inbox)[1])?.minX, 120)
    },
    test("a double-click on its padding puts a note there: at its foot under everything, in a gap between the two") {
        let h = harness(), inbox = h.inbox(), low = h.note("Low"), high = h.note("High")
        h.editor.put([low], in: inbox)
        h.editor.put([high], in: inbox)                                     // 128 to 180, 196 to 248
        h.click(at: CGPoint(x: 380 + 10, y: 188))
        h.press(at: CGPoint(x: 380 + 10, y: 188), clickCount: 2)
        expectEqual(h.line(inbox).count, 3)
        let between = h.line(inbox)[1]
        expectEqual(h.frame(between), CGRect(x: 120, y: 196, width: 260, height: 52), "the size it keeps, before the button is up")
        h.release()
        expectEqual([h.line(inbox)[0], h.line(inbox)[2]], [high, low])
        expectEqual(h.editor.editingShapeID, between)
        expectEqual(h.frame(between), CGRect(x: 120, y: 196, width: 260, height: 52))
        h.editor.transact { $0.update(between, as: StickyNote.self) { $0.props.text = "Between" } }
        h.editor.endEditing()
        let foot = try require(h.frame(inbox)).maxY - 6
        h.click(at: CGPoint(x: 110, y: foot))
        h.click(at: CGPoint(x: 110, y: foot), clickCount: 2)
        expectEqual(h.line(inbox).count, 4)
        expectEqual(h.line(inbox).last, h.editor.editingShapeID)
    },
    test("a title's pill has room of its own over the note it names") {
        let h = harness(), inbox = h.inbox(), low = h.note("Low"), named = h.note("Named", titled: "Plans")
        h.editor.put([low], in: inbox)
        h.editor.put([named], in: inbox)
        let reach = h.editor.adornmentExtent(of: try require(h.editor.document[named]))
        expect(reach > 10)
        expectEqual(h.frame(named)?.minY, 128 + reach)
        h.editor.transact { $0.move(named, below: low) }
        expectEqual(h.frame(low)?.minY, 128)
        expectEqual(h.frame(named)?.minY, 196 + reach)
        h.editor.transact("Rename") { $0.update(named) { $0[TitleProperty.self] = nil } }
        expectEqual(h.frame(named)?.minY, 196, "and none once it has no name")
    },
    test("a frame, a subboard and another inbox go in, with what they hold, and come out again") {
        let h = harness(), inbox = h.inbox()
        let frame = h.add(Frame(frame: CGRect(x: 600, y: 100, width: 400, height: 200))), held = h.note("Held")
        h.editor.put([held], in: frame)
        h.editor.transact { $0.setContainer(frame, to: inbox) }
        expectEqual(h.frame(frame)?.minX, 120)
        expectEqual(h.editor.holder(of: held), frame)
        let other = h.inbox(at: CGPoint(x: 900, y: 500))
        h.editor.put([h.note("Deep")], in: other)
        h.editor.put([other], in: inbox)
        expectEqual(h.line(inbox), [other, frame])
        h.editor.transact { transaction in
            transaction.translate([other], by: CGPoint(x: 900, y: 0))
            _ = transaction.settle([other])
        }
        expectEqual(h.line(inbox), [frame])
        expectEqual(h.line(other).count, 1)
    },
    test("typed in as it's edited, a note moves those under it as it grows") {
        let h = harness(), inbox = h.inbox(), low = h.note("Low"), high = h.note("High")
        h.editor.put([low], in: inbox)
        h.editor.put([high], in: inbox)
        h.editor.transact { transaction in
            transaction.update(high, as: StickyNote.self) { $0.props.text = "One\nTwo\nThree\nFour\nFive" }
            transaction.update(high) { $0 = h.editor.registry.derived($0) }
        }
        let grown = try require(h.frame(high))
        expect(grown.height > 60, "\(grown.height)")
        expectEqual(h.frame(low)?.minY, grown.maxY + 16)
        expectEqual(h.frame(inbox)?.maxY, (h.frame(low)?.maxY ?? 0) + 16 + 34)
    },
    test("saved and read back, it's as it was, order and all") {
        let h = harness(), inbox = h.inbox()
        for text in ["One", "Two", "Three"] { h.editor.put([h.note(text)], in: inbox) }
        let codec = BoardCodec(registry: h.editor.registry)
        let read = try codec.decode(codec.encode(h.editor.document)).document
        let kinds = h.editor.registry.containingKinds
        let texts = read.contents(of: inbox, containingKinds: kinds).reversed().map { read[$0]?.typed(as: StickyNote.self)?.props.text.plainText() }
        expectEqual(texts, ["Three", "Two", "One"])
        expectEqual(read[inbox]?.box, h.editor.document[inbox]?.box)
    },
    test("canvas draw puts shapes in it first, together, as they're written, whatever is there and however many; what's below it makes way") {
        let h = harness(), inbox = h.inbox(titled: "Triage"), old = h.note("Old"), under = h.note("Under", at: CGPoint(x: 100, y: 260))
        h.editor.put([old], in: inbox)
        try h.draw("""
            sticky-note "A" in "Triage" text: "One"
            sticky-note "B" in "Triage" text: "Two"
            sticky-note "C" in "Triage" text: "Three"
            """)
        expectEqual(h.titles(inbox), ["A", "B", "C", nil])
        expect(try require(h.frame(under)).minY > (try require(h.frame(inbox))).maxY, "pushed down as it grew")
        try h.draw((1...30).map { "sticky-note \"N\($0)\" in \"Triage\" text: \"More\"" }.joined(separator: "\n"))
        expectEqual(h.titles(inbox).count, 34)
        expectEqual(h.titles(inbox).prefix(2), ["N1", "N2"])
    },
    test("canvas draw stands one below or above another in it, with in or without, and says when a placement says something a line doesn't go by") {
        let h = harness(), inbox = h.inbox(titled: "Triage")
        try h.draw("""
            sticky-note "A" in "Triage"
            sticky-note "B" in "Triage"
            """)
        try h.draw("""
            sticky-note "Under A" in "Triage" below "A"
            sticky-note "Next" in "Triage" below "A"
            sticky-note "Over B" above "B"
            sticky-note "Last" below "B"
            """)
        expectEqual(h.titles(inbox), ["A", "Under A", "Next", "Over B", "B", "Last"])
        try h.draw(#"sticky-note "A" below "Last""#)
        expectEqual(h.titles(inbox), ["Under A", "Next", "Over B", "B", "Last", "A"], "restated, it moves")
        let said = try h.draw(#"sticky-note "Beside" in "Triage" right of "B""#)
        expectEqual(h.titles(inbox).first, "Beside")
        expectEqual(said["warnings"]?.arrayValue?.compactMap { $0["message"]?.stringValue },
                    [#""Triage" keeps what it holds in a line, so "Beside" stands in that: below or above something in it is all that says where"#])
    },
    test("canvas draw keeps the written order when one of them says where it goes, at the top and under one there") {
        let h = harness(), inbox = h.inbox(titled: "Triage")
        try h.draw("""
            sticky-note "A" in "Triage"
            sticky-note "B" in "Triage" below "A"
            sticky-note "C" in "Triage"
            """)
        expectEqual(h.titles(inbox), ["A", "B", "C"])
        try h.draw("""
            sticky-note "D" below "A"
            sticky-note "E" below "D"
            sticky-note "F" below "A"
            sticky-note "G" above "C"
            sticky-note "H" in "Triage"
            """)
        expectEqual(h.titles(inbox), ["H", "A", "D", "E", "F", "B", "G", "C"])
    },
    test("canvas draw never stands an inbox in itself: placed by what it holds, or by what's in one it holds, it's refused as a frame is") {
        let h = harness(), inbox = h.inbox(titled: "Triage")
        try h.draw(#"sticky-note "A" in "Triage""#)
        guard case .failure(let refused) = drawInProcess(#"inbox "Triage" below "A""#, on: h.editor) else { throw RequireFailed() }
        expectEqual(refused.reason, "unsupported")
        try h.draw("""
            frame "Plan" size: 700x600 right of "Triage"
            inbox "Deep" in "Plan"
            sticky-note "Low" in "Deep"
            """)
        guard case .failure(let outer) = drawInProcess(#"frame "Plan" below "Low""#, on: h.editor) else { throw RequireFailed() }
        expectEqual(outer.reason, "unsupported")
        expectEqual(h.titles(inbox), ["A"])
    },
    test("canvas draw makes one with what goes in it, places others clear of both, and takes a shape out again by putting it elsewhere") {
        let h = harness()
        try h.draw("""
            inbox "Triage"
            sticky-note "A" in "Triage" text: "One"
            sticky-note "B" in "Triage" text: "Two"
            sticky-note "Out" right of "B" text: "Beside it"
            frame "Plan" size: 500x400 right of "Out"
            """)
        let inbox = try require(h.id("Triage")), out = try require(h.id("Out")), plan = try require(h.id("Plan"))
        expectEqual(h.titles(inbox), ["A", "B"])
        expectEqual(h.editor.holder(of: out), nil)
        expect(try require(h.frame(out)).minX > (try require(h.frame(inbox))).maxX)
        // By its id, as a shape goes from one frame into another.
        let filed = try require(h.id("A"))
        try h.draw("sticky-note #\(filed) in \"Plan\"")
        expectEqual(h.titles(inbox), ["B"])
        expectEqual(h.editor.holder(of: filed), plan)
        try h.draw("sticky-note #\(filed) in \"Triage\" below \"B\"")
        expectEqual(h.titles(inbox), ["B", "A"])
        let sized = try h.draw(#"inbox "Big" size: 600x600 below "Plan""#)
        expectEqual(h.frame(try require(h.id("Big")))?.size, Inbox.emptySize)
        expectEqual(sized["warnings"]?.arrayValue?.count, 1)
    },
    test("nothing drawn with no word of an inbox lands in one: beside something in it, it's past its edge") {
        let h = harness(), inbox = h.inbox(titled: "Triage")
        try h.draw("""
            sticky-note "Wide" in "Triage" size: 700x
            sticky-note "Narrow" in "Triage"
            """)
        try h.draw(#"sticky-note "Beside" right of "Narrow""#)
        expectEqual(h.titles(inbox), ["Wide", "Narrow"])
        expect(try require(h.frame(try require(h.id("Beside")))).minX > (try require(h.frame(inbox))).maxX)
    },
    test("canvas draw refuses a locked one, and one that takes no such shape, in its words") {
        let h = harness(), inbox = h.inbox(titled: "Triage")
        h.editor.transact { $0.update(inbox) { $0[ConstraintsProperty.self] = ConstraintList([Constraint(says: "no subboards", query: ":not(subboard)")]) } }
        guard case .failure(let refused) = drawInProcess(#"subboard "Deep" in "Triage""#, on: h.editor) else { throw RequireFailed() }
        expectEqual(refused.reason, "cannot_contain")
        expect(refused.message.contains("no subboards"), refused.message)
        h.editor.transact { $0.update(inbox) { $0[LockedProperty.self] = true } }
        guard case .failure(let locked) = drawInProcess(#"sticky-note "A" in "Triage""#, on: h.editor) else { throw RequireFailed() }
        expectEqual(locked.reason, "read_only")
    },
    test("Move To puts shapes first in it, in the order they read, and Move Near right under the one named") {
        let h = harness(), inbox = h.inbox(titled: "Triage"), old = h.note("Old", titled: "Old"), last = h.note("Last", titled: "Last")
        for id in [last, old] { h.editor.put([id], in: inbox) }
        let low = h.note("Low", titled: "Low", at: CGPoint(x: 900, y: 500)), high = h.note("High", titled: "High", at: CGPoint(x: 900, y: 300))
        h.editor.selectedShapeIDs = [low, high]
        let commands = try require(h.editor.slashCommands), move = try require(commands.command(named: "move-to", for: .selection([low, high])))
        expect(commands.run(move, with: SlashArguments([.shape(inbox, label: "Triage")])))
        expectEqual(h.titles(inbox), ["High", "Low", "Old", "Last"])
        expect(commands.run("move-near", on: high, with: SlashArguments([.shape(old, label: "Old")])))
        expectEqual(h.titles(inbox), ["Low", "Old", "High", "Last"])
        expectEqual(h.frame(high)?.minX, 120)
    },
    test("dragging its rows in the table of contents reorders it, and a row from outside goes in where it's dropped") {
        let h = harness(), inbox = h.inbox(titled: "Triage")
        try h.draw("""
            sticky-note "A" in "Triage"
            sticky-note "B" in "Triage"
            sticky-note "C" in "Triage"
            """)
        let contents = try require(h.editor.tableOfContents), a = try require(h.id("A")), c = try require(h.id("C"))
        expect(contents.beginDrag(from: c) && contents.drop(on: ContentsDropTarget(row: a, zone: .above)))
        expectEqual(h.titles(inbox), ["C", "A", "B"])
        expectEqual(h.frame(c)?.minY, h.editor.adornmentExtent(of: try require(h.editor.document[c])) + 128)
        let out = h.note("Out", titled: "Out")
        expect(contents.beginDrag(from: out) && contents.drop(on: ContentsDropTarget(row: a, zone: .below)))
        expectEqual(h.titles(inbox), ["C", "A", "Out", "B"])
    },
    test("Create Frame round things in it puts the frame in the column where they stood, with its padding") {
        let h = harness(), inbox = h.inbox()
        let notes = ["One", "Two", "Three", "Four"].map { h.note($0) }
        for id in notes.reversed() { h.editor.put([id], in: inbox) }
        h.editor.selectedShapeIDs = [notes[1], notes[2]]
        h.editor.perform(.createFrame)
        h.editor.endEditing()
        let line = h.line(inbox)
        expectEqual([line.first, line.last], [notes[0], notes[3]])
        expectEqual(line.count, 3)
        let frame = line[1]
        expectEqual(h.editor.document[frame]?.kind, Frame.kind)
        expectEqual([notes[1], notes[2]].map { h.editor.holder(of: $0) }, [frame, frame])
        expectEqual(h.frame(frame)?.width, 260 + 64)
        expectEqual(h.frame(inbox)?.width, 260 + 64 + 40)
        expectEqual(h.editor.undoHistory.undoName, "Create Frame")
        h.editor.undo()
        expectEqual(h.line(inbox), notes)
    },
    test("things grouped are dragged in together, in the order they read, and the group stays") {
        let h = harness(), inbox = h.inbox(), old = h.note("Old")
        h.editor.put([old], in: inbox)
        let low = h.note("Low", at: CGPoint(x: 900, y: 420)), high = h.note("High", at: CGPoint(x: 900, y: 300))
        h.editor.selectedShapeIDs = [low, high]
        h.editor.perform("group")
        let start = CGPoint(x: 910, y: 340)
        h.press(at: start)
        h.drag(to: CGPoint(x: 500, y: 300))
        h.drag(to: CGPoint(x: 160, y: 140))
        h.release()
        expectEqual(h.line(inbox).count, 3)
        expectEqual(h.line(inbox).filter { $0 != old }, [high, low])
        expectEqual(h.editor.selectedShapeIDs, [low, high])
    },
    test("a sticky nobody made another size is a line tall and as wide as the column once it's dragged in, taller for its words; one somebody did stays as it is") {
        let h = harness(), inbox = h.inbox()
        let long = "A thought that takes a good deal more than one line of a note to say, and goes on for a while after that, as they do"
        let square = h.sticky("Short", StickyNote.placedSize, given: 220, at: CGPoint(x: 700, y: 50))
        let wordy = h.sticky(long, StickyNote.placedSize, given: 220, at: CGPoint(x: 1_000, y: 50))
        let drawn = h.sticky("Drawn", StickyNote.defaultSize, given: nil, at: CGPoint(x: 1_300, y: 50))
        let tall = h.sticky("Tall", CGSize(width: 220, height: 300), given: 300, at: CGPoint(x: 700, y: 600))
        let wide = h.sticky("Wide", CGSize(width: 400, height: 220), given: 220, at: CGPoint(x: 1_000, y: 600))
        for id in [square, wordy, drawn, tall, wide] { h.dragIn(id) }
        expectEqual([square, drawn].map { h.frame($0)?.size }, Array(repeating: CGSize(width: 260, height: 52), count: 2))
        let grown = try require(h.frame(wordy)).size
        expect(grown.width == 260 && grown.height > 80 && grown.height < 160, "\(grown)")
        expectEqual([tall, wide].map { h.frame($0)?.size }, [CGSize(width: 220, height: 300), CGSize(width: 400, height: 220)])
        expectEqual(Set(h.line(inbox)), [square, wordy, drawn, tall, wide])
        h.editor.undo()
        h.editor.undo()
        h.editor.undo()
        expectEqual(h.frame(drawn)?.size, StickyNote.defaultSize, "undone, it's as it was")
    },
    test("made a square again in the column it stays one, reordered or not, and one taken out keeps the size it had there") {
        let h = harness(), inbox = h.inbox(), other = h.note("Other")
        let note = h.sticky("Note", StickyNote.placedSize, given: 220)
        for id in [other, note] { h.editor.put([id], in: inbox) }
        expectEqual(h.frame(note)?.size, CGSize(width: 260, height: 52))
        h.editor.transact { transaction in
            transaction.update(note) { $0 = h.editor.registry.sized($0, to: CGRect(origin: $0.box!.origin, size: StickyNote.placedSize), giving: .both, in: h.editor.shapeContext) }
        }
        h.editor.transact { _ = $0.stepInLine([note], towardFirst: false) }
        expectEqual(h.line(inbox), [other, note])
        expectEqual(h.frame(note)?.size, StickyNote.placedSize)
        h.editor.put([other], in: nil)
        expectEqual(h.frame(other)?.size, CGSize(width: 260, height: 52))
    },
    test("Move To, a row dropped on it and a paste make a sticky a line tall as a drag does") {
        let h = harness(), inbox = h.inbox(titled: "Triage"), low = CGSize(width: 260, height: 52)
        let moved = h.sticky("Moved", StickyNote.placedSize, given: 220), row = h.sticky("Row", StickyNote.defaultSize, given: nil)
        let commands = try require(h.editor.slashCommands)
        expect(commands.run("move-to", on: moved, with: SlashArguments([.shape(inbox, label: "Triage")])))
        expectEqual(h.frame(moved)?.size, low)
        let contents = try require(h.editor.tableOfContents)
        expect(contents.beginDrag(from: row) && contents.drop(on: ContentsDropTarget(row: moved, zone: .below)))
        expectEqual(h.line(inbox), [moved, row])
        expectEqual(h.frame(row)?.size, low)
        let copied = h.sticky("Copied", StickyNote.placedSize, given: 220, at: CGPoint(x: 130, y: 120))      // over it, not in it
        h.editor.selection = copied
        h.editor.perform(.copy)
        h.editor.perform(.paste)
        let pasted = try require(h.editor.selection)
        expect(pasted != copied)
        expect(h.line(inbox).contains(pasted), "it lands over the inbox, so it goes in")
        expectEqual(h.frame(pasted)?.size, low)
        expectEqual(h.frame(copied)?.size, StickyNote.placedSize, "the one copied is as it was")
    },
    test("canvas draw puts notes in it a line tall, and says so of the ones it moves in; one with a size: is that size") {
        let h = harness(), inbox = h.inbox(titled: "Triage")
        _ = h.sticky("Loose", StickyNote.placedSize, given: 220, titled: "Loose")
        try h.draw("""
            sticky-note "Thin" in "Triage" text: "One line"
            sticky-note "Sized" in "Triage" size: 260x200 text: "One line"
            sticky-note "Square" in "Triage" size: 220x220
            sticky-note "Wide" in "Triage" size: 320x text: "One line"
            sticky-note "Loose" in "Triage"
            sticky-note "Elsewhere" right of "Triage"
            sticky-note "Below" below "Triage" gap: 30
            """)
        expectEqual(h.titles(inbox), ["Thin", "Sized", "Square", "Wide", "Loose"])
        @MainActor func size(_ title: String) -> CGSize? { h.id(title).flatMap { h.frame($0) }?.size }
        for title in ["Thin", "Loose"] { expectEqual(size(title), CGSize(width: 260, height: 52), title) }
        expectEqual(size("Sized"), CGSize(width: 260, height: 200))
        expectEqual(size("Square"), StickyNote.placedSize)
        expectEqual(size("Wide")?.width, 320)
        expectEqual(size("Elsewhere"), StickyNote.defaultSize, "in no line, a note is a note's size")
        // Laid out by the size they end up: what is put under it is where it was asked for, not where a taller line would have had it.
        let below = try require(h.id("Below")), over = h.editor.adornmentExtent(of: try require(h.editor.document[below]))
        let gap = try require(h.frame(below)).minY - (try require(h.frame(inbox))).maxY
        expect(gap >= 30 && gap <= 30 + over + 1, "\(gap)")
        let again = try h.draw(#"sticky-note "Thin" text: "Two""#)
        expectEqual(again["changes"]?.arrayValue?.count, 1)
        expectEqual(size("Thin"), CGSize(width: 260, height: 52))
    },
    test("a frame reordered in it, or dropped in it, is one more thing in the column, and takes nothing it was let go over") {
        let h = harness(), inbox = h.inbox()
        let notes = ["One", "Two", "Three", "Four"].map { h.note($0) }
        let frame = h.frame(at: CGRect(x: 900, y: 100, width: 300, height: 200))
        h.editor.put([frame], in: inbox)
        for id in notes.reversed() { h.editor.put([id], in: inbox) }
        expectEqual(h.line(inbox), notes + [frame])
        let edge = try require(h.frame(frame)), at = CGPoint(x: edge.minX + 1, y: edge.midY)      // a frame is taken by its edge
        h.press(at: at)
        for step in 1...4 { h.drag(to: at - CGPoint(x: 0, y: 45 * CGFloat(step))) }
        h.release()
        expectEqual(h.line(inbox).count, 5)
        expect(h.line(inbox).last != frame, "it moved up")
        expectEqual(notes.map { h.editor.holder(of: $0) }, Array(repeating: inbox, count: 4))
        let other = h.frame(at: CGRect(x: 900, y: 100, width: 300, height: 200))
        h.press(at: CGPoint(x: 901, y: 200))
        h.drag(to: CGPoint(x: 500, y: 200))
        h.drag(to: CGPoint(x: 102, y: 230))
        h.release()
        expectEqual(h.editor.holder(of: other), inbox)
        expectEqual(h.line(inbox).count, 6)
    },
    test("a frame drawn round notes in it with the Frame tool holds them, as one drawn on the board does") {
        let h = harness(), inbox = h.inbox()
        let notes = ["One", "Two", "Three"].map { h.note($0) }
        for id in notes.reversed() { h.editor.put([id], in: inbox) }
        h.editor.setTool(ToolID(placing: Frame.kind))
        h.press(at: CGPoint(x: 112, y: 188))
        h.drag(to: CGPoint(x: 300, y: 300))
        h.drag(to: CGPoint(x: 390, y: 320))
        h.release()
        let frame = try require(h.editor.document.shapes.first { $0.kind == Frame.kind }?.id)
        expectEqual(h.editor.holder(of: frame), inbox)
        expectEqual(notes.map { h.editor.holder(of: $0) }, [inbox, frame, frame])
    },
    test("a note in it dragged taller pushes what is under the inbox as the drag ends, by as much; dragged back, nothing") {
        let h = harness(), inbox = h.inbox(), note = h.note("One")
        h.editor.put([note], in: inbox)
        let foot = try require(h.frame(inbox)).maxY, card = h.note("Below", at: CGPoint(x: 100, y: foot + 30))
        h.editor.selection = note
        let from = try require(h.frame(note)), handle = CGPoint(x: from.midX, y: from.maxY)
        h.move(to: handle)
        h.press(at: handle)
        h.drag(to: handle + CGPoint(x: 0, y: 100))
        h.drag(to: handle + CGPoint(x: 0, y: 200))
        expectEqual(h.frame(card)?.minY, foot + 30, "as it's dragged, nothing else moves")
        h.release()
        expectEqual(h.frame(note)?.height, 252)
        expectEqual(h.frame(card)?.minY, foot + 230)
        expectEqual(h.editor.undoHistory.undoName, "Resize")
        h.editor.undo()
        expectEqual(h.frame(card)?.minY, foot + 30)
        expectEqual(h.frame(inbox)?.maxY, foot)
    },
    test("an empty note that was in it already stays, opened and left, with the arrow to it") {
        let h = harness(), inbox = h.inbox(), blank = h.sticky("", StickyNote.placedSize, given: 220), other = h.note("Other", at: CGPoint(x: 900, y: 100))
        h.dragIn(blank)
        expectEqual(h.line(inbox), [blank])
        let arrow = ShapeRecord(Arrow(start: .bound(ArrowBinding(shapeID: other, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false)),
                                      end: .bound(ArrowBinding(shapeID: blank, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false))))
        h.editor.transact { $0.insert(arrow) }
        let count = h.editor.document.shapes.count
        h.editor.selection = blank
        expect(h.key(Chord(.return)))
        expectEqual(h.editor.editingShapeID, blank)
        h.editor.endEditing()
        expectEqual(h.line(inbox), [blank])
        expectEqual(h.editor.document.shapes.count, count)
        expect(h.editor.document[arrow.id] != nil)
    },
    test("a new note in it left empty goes, whether a double-click, command-return or shift-return put it there") {
        let h = harness(), inbox = h.inbox(), note = h.note("One")
        h.editor.put([note], in: inbox)
        let count = h.editor.document.shapes.count
        @MainActor func leavesNothing(_ said: String, line: UInt = #line) {
            expect(h.editor.editingShapeID != nil && h.editor.editingShapeID != note, said, line: line)
            expectEqual(h.line(inbox).count, 2, said, line: line)
            h.editor.endEditing()
            expectEqual(h.line(inbox), [note], said, line: line)
            expectEqual(h.editor.document.shapes.count, count, said, line: line)
        }
        h.click(at: CGPoint(x: 390, y: 200))
        h.click(at: CGPoint(x: 390, y: 200), clickCount: 2)
        leavesNothing("a double-click")
        for (chord, said) in [(Chord(.return, .command), "command-return"), (Chord(.return, .shift), "shift-return")] {
            h.editor.selection = note
            expect(h.key(chord), said)
            leavesNothing(said)
        }
    },
    test("a copy of it, and of a note in it, is as big as the original, a line tall or not") {
        let h = harness(), inbox = h.inbox(titled: "Triage")
        try h.draw("""
            sticky-note "Square" in "Triage" size: 220x220
            sticky-note "Thin" in "Triage" text: "One line"
            """)
        let sizes = h.line(inbox).map { h.frame($0)?.size }
        expectEqual(sizes, [StickyNote.placedSize, CGSize(width: 260, height: 52)])
        h.editor.selection = inbox
        h.editor.duplicateSelection()
        let copy = try require(h.editor.selection)
        expect(copy != inbox)
        expectEqual(h.line(copy).map { h.frame($0)?.size }, sizes)
        expectEqual(h.frame(copy)?.size, h.frame(inbox)?.size)
        h.editor.undo()
        h.editor.selection = inbox
        h.editor.perform(.copy)
        h.editor.perform(.paste)
        expectEqual(h.line(try require(h.editor.selection)).map { h.frame($0)?.size }, sizes)
        h.editor.undo()
        h.editor.selection = h.line(inbox).first
        h.editor.duplicateSelection()
        expectEqual(h.line(inbox).count, 3)
        expectEqual(h.frame(try require(h.editor.selection))?.size, StickyNote.placedSize)
    },
    test("copies dragged off with option are under the pointer all the way, each over the one it is of") {
        let h = harness(), inbox = h.inbox(), notes = ["One", "Two", "Three"].map { h.note($0) }
        for id in notes.reversed() { h.editor.put([id], in: inbox) }
        let was = notes.map { h.frame($0) }
        h.editor.selectedShapeIDs = [notes[0], notes[1]]
        h.hold(.option)
        h.press(at: CGPoint(x: 250, y: 150))
        h.drag(to: CGPoint(x: 260, y: 160))
        let copies = h.editor.selectedShapeIDs
        expectEqual(copies.count, 2)
        expect(!copies.contains(notes[0]))
        h.drag(to: CGPoint(x: 750, y: 550))
        expectEqual(Set(copies.compactMap { h.frame($0)?.minY }), [128 + 400, 196 + 400])
        expectEqual(copies.compactMap { h.frame($0)?.minX }, [620, 620])
        h.release()
        h.hold([])
        expectEqual(h.line(inbox), notes)
        expectEqual(notes.map { h.frame($0) }, was)
        expectEqual(copies.map { h.editor.holder(of: $0) }, [nil, nil])
    },
    test("Move Out of a frame in it puts the shape in the column, right under the frame") {
        let h = harness(), inbox = h.inbox(), last = h.note("Last"), frame = h.frame(at: CGRect(x: 900, y: 100, width: 400, height: 300))
        let inside = h.note("Inside", at: CGPoint(x: 940, y: 200))
        h.editor.put([inside], in: frame)
        h.editor.put([last], in: inbox)
        h.editor.put([frame], in: inbox)
        expectEqual(h.line(inbox), [frame, last])
        expect(try require(h.editor.constraintIndex).moveOut(inside, of: .shape(frame)))
        expectEqual(h.line(inbox), [frame, inside, last])
        expectEqual(h.editor.undoHistory.undoName, "Move Out")
        h.editor.undo()
        expectEqual(h.line(inbox), [frame, last])
        expectEqual(h.editor.holder(of: inside), frame)
    },
    test("canvas draw giving a card or a frame in it another size leaves the order as it was") {
        let h = harness(), inbox = h.inbox(titled: "Triage")
        try h.draw("""
            subboard "Plans" in "Triage" size: 240x160
            frame "Later" in "Triage" size: 200x100
            sticky-note "One" in "Triage" text: "1"
            sticky-note "Two" in "Triage" text: "2"
            sticky-note "Three" in "Triage" text: "3"
            """)
        let order = ["Plans", "Later", "One", "Two", "Three"]
        expectEqual(h.titles(inbox), order)
        try h.draw(#"subboard "Plans" size: 300x600"#)
        expectEqual(h.titles(inbox), order)
        expectEqual(h.frame(try require(h.id("Plans")))?.size, CGSize(width: 300, height: 600))
        try h.draw(#"frame "Later" size: 300x500"#)
        expectEqual(h.titles(inbox), order)
        expectEqual(h.editor.holder(of: try require(h.id("One"))), inbox, "and the frame takes in nothing")
    },
    test("the arrow keys carry a note into it, a tap at a time") {
        let h = harness(), inbox = h.inbox(), old = h.note("Old"), note = h.note("Note", at: CGPoint(x: -200, y: 120))
        h.editor.put([old], in: inbox)
        h.editor.selection = note
        for _ in 0..<60 where h.editor.holder(of: note) == nil { expect(h.key(Chord(.right, .shift))) ; h.editor.keysReleased() }
        expectEqual(h.editor.holder(of: note), inbox)
        expectEqual(Set(h.line(inbox)), [old, note])
        expectEqual(h.frame(note)?.minX, 120)
    },
    test("the inbox dragged while a note in it grows is right again as it's let go; so is one a note is put back in with Escape") {
        let h = harness(), inbox = h.inbox(), notes = ["One", "Two"].map { h.note($0) }
        for id in notes.reversed() { h.editor.put([id], in: inbox) }
        let rewritten = h.editor.registry.derived(AnyShapeRecord(ShapeRecord(StickyNote(frame: CGRect(x: 0, y: 0, width: 260, height: 52),
                                                                                       text: MentionText(plain: "1\n2\n3\n4\n5")))))
        let tall = try require(rewritten.box).height
        h.press(at: CGPoint(x: 106, y: 112))
        h.drag(to: CGPoint(x: 206, y: 162))
        h.drag(to: CGPoint(x: 306, y: 212))
        h.editor.transact("Rewrite") { transaction in
            transaction.update(notes[0], as: StickyNote.self) { note in
                note.props.text = MentionText(plain: "1\n2\n3\n4\n5")
                note.props.givenHeight = nil
                note.frame.size.height = tall
            }
        }
        h.drag(to: CGPoint(x: 316, y: 212))
        h.release()
        let first = try require(h.frame(notes[0])), second = try require(h.frame(notes[1]))
        expect(first.height > 52)
        expectEqual(second.minY, first.maxY + 16)
        expectEqual(h.frame(inbox)?.maxY, second.maxY + 50)
        // A note dragged off, and something else done to the column meanwhile.
        let at = CGPoint(x: first.midX, y: first.maxY - 8)
        h.press(at: at)
        h.drag(to: at + CGPoint(x: 300, y: 0))
        h.drag(to: at + CGPoint(x: 500, y: 0))
        let new = h.note("New")
        h.editor.put([new], in: inbox)
        h.editor.cancel()
        h.release()
        let line = h.line(inbox).compactMap { h.frame($0) }
        expectEqual(line.count, 3)
        for (above, below) in zip(line, line.dropFirst()) { expectEqual(below.minY, above.maxY + 16) }
    },
    test("a constraint's chip on a card in it has room under what stands over it, from the step that adds it to the one that takes it off") {
        let h = harness(), inbox = h.inbox(), note = h.note("Over")
        try h.draw(#"subboard "Plans""#)
        let board = try require(h.id("Plans"))
        h.editor.transact { $0.update(board) { $0[TitleProperty.self] = nil } }
        h.editor.put([board], in: inbox)
        h.editor.put([note], in: inbox)
        @MainActor func gap() throws -> CGFloat { try require(h.frame(board)).minY - (try require(h.frame(note))).maxY }
        let plain = try gap(), constraint = Constraint(says: "Only tasks", query: "sticky-note")
        let writer = try require(h.editor.constraintWriter)
        expect(writer.add(constraint, to: .shape(board)))
        let over = h.editor.adornmentExtent(of: try require(h.editor.document[board]))
        expect(over > 0)
        expect(try gap() >= plain + over - 0.5)
        h.editor.undo()
        expectEqual(try gap(), plain)
        h.editor.redo()
        expect(try gap() >= plain + over - 0.5)
        expect(writer.remove(constraint, from: .shape(board)))
        expectEqual(try gap(), plain)
    },
])
