import AppKit
import Arrows
import Calendars
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import Frames
import Geometry
import GitHub
import Mentions
import Prompts
import Scheduling
import Selection
import StickyNotes
import Subboards
import TableOfContents
import TestKit
import TextEditing
import Titles

// Time set aside on a day, as shipped: a board put down at a time, what's dragged into it, and it dragged into a meeting. It takes the core's drag,
// Moving's cards, Scheduling's times and Subboards' card together.

@MainActor private final class BlockDesk {
    let desk: CalendarDesk
    var editor: CanvasEditor { desk.editor }
    let meeting: CGRect

    init() throws {
        desk = try CalendarDesk("Today", [CalendarEvent(key: EventKey("webhooks"), calendar: CalendarName(id: "w", title: "Work", color: "#1BADF8"), title: "Webhooks design",
                                                        start: dayStart.addingTimeInterval(14 * 3600), end: dayStart.addingTimeInterval(15 * 3600))])
        desk.editor.turn(GitHubKit.self, on: true)
        desk.editor.undoHistory.seal()
        meeting = try require(desk.editor.document.shapes.first { $0.kind == MeetingCard.kind }?.box)
        desk.editor.viewportDidResize(to: CGSize(width: 1400, height: 900))
        desk.editor.camera = Camera(origin: CGPoint(x: 0, y: meeting.minY - 300), zoom: 1)
    }

    func at(_ hour: Double, x: CGFloat = 150) -> CGPoint { CGPoint(x: meeting.minX + x, y: meeting.minY + (hour - 14) * HourScale.hour) }

    /// B and a click at four and a bit: the name being typed.
    func press() throws -> ShapeID {
        expect(desk.h.key("b"))
        desk.h.click(at: desk.h.view(at(16.2)))
        return try require(editor.document.shapes.last { $0.kind == Subboard.kind }).id
    }

    func field() throws -> EditingTextView {
        let field = try require(editor.makeEditingView()?.view as? TitleField).field
        return field
    }
    func escape() throws { try field().doCommand(by: #selector(NSResponder.cancelOperation(_:))) }

    func name(_ text: String) throws {
        let field = try require(editor.makeEditingView()?.view as? TitleField).field
        field.insertText(text, replacementRange: NSRange(location: 0, length: 0))
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        editor.undoHistory.seal()
    }

    func add(_ record: AnyShapeRecord) -> ShapeID {
        editor.transact { $0.insert(record) }
        editor.undoHistory.seal()
        return record.id
    }
    func pull(_ number: Int, _ origin: CGPoint) -> ShapeID {
        add(AnyShapeRecord(ShapeRecord(PullRequestCard(frame: CGRect(origin: origin, size: CGSize(width: 300, height: 120)), pull: PullName("acme/shop#\(number)")))))
    }
    func note(_ text: String, _ origin: CGPoint) -> ShapeID {
        add(AnyShapeRecord(ShapeRecord(StickyNote(frame: CGRect(origin: origin, size: CGSize(width: 200, height: 120)), text: MentionText(plain: text)))))
    }

    /// Dragged by its middle, or by its right end, to a point; the card lit there.
    @discardableResult
    func drag(_ id: ShapeID, to point: CGPoint, byItsEnd: Bool = false, release: Bool = true) throws -> ShapeID? {
        editor.selectedShapeIDs = []
        let frame = try require(editor.shapeContext.frame(of: id)), grip = CGPoint(x: byItsEnd ? frame.maxX - 20 : frame.midX, y: frame.midY)
        desk.h.press(at: desk.h.view(grip))
        desk.h.drag(to: desk.h.view(grip + CGPoint(x: 20, y: 20)))
        desk.h.drag(to: desk.h.view(point))
        let lit = editor.dropTargetID
        if release {
            desk.h.release()
            desk.h.wait(400)
        }
        return lit
    }

    func slot(_ id: ShapeID) -> Slot? { editor.file.record(id)?[SlotProperty.self] }
    func inside(_ id: ShapeID) -> [ShapeID] { editor.file[BoardID(owner: id)].shapes.map(\.id) }
}

private func bound(_ id: ShapeID) -> ArrowTerminal { .bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false)) }

private let dayStart: Date = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return CivilDay("2026-12-28")!.start(in: calendar)
}()

@MainActor let dayBlockShippedTests = Suite("Time set aside on a day, as shipped", [
    test("over empty hours nothing says a block would be made of what a skill keeps; a note over a skill's page there goes to the page") {
        let desk = try BlockDesk(), editor = desk.editor
        editor.turn(PromptKit.self, on: true)
        var skill = ShapeRecord(Skill(frame: CGRect(x: desk.meeting.minX - 700, y: desk.meeting.minY, width: 400, height: 300)))
        skill[TitleProperty.self] = "tidy"
        editor.transact { transaction in
            transaction.insert(skill)
            transaction.addFile(SkillFile(frame: CGRect(x: desk.meeting.minX - 676, y: desk.meeting.minY + 40, width: 340, height: 100), text: "# Hi\n"),
                                at: .main, to: skill.id)
        }
        editor.undoHistory.seal()
        desk.desk.h.wait(60)
        let main = try require(SkillContents(of: skill.id, on: editor.document)?.main?.id), was = editor.document[main]?.box
        try desk.drag(main, to: desk.at(16.5), release: false)
        expectEqual(editor.makesOnDrop, false, "no block is offered of what will go back")
        desk.desk.h.release()
        desk.desk.h.wait(400)
        expectEqual(editor.document[main]?.box, was)
        expectEqual(editor.document.shapes.filter { $0.kind == Subboard.kind }.count, 0)
        // The skill itself lies on the hours as a container does, and a note over its page there is the page's.
        editor.transact { $0.translate([skill.id], by: desk.at(16) - (editor.document[skill.id]?.box?.origin ?? .zero)) }
        editor.undoHistory.seal()
        desk.desk.h.wait(60)
        let note = desk.note("warmly", CGPoint(x: desk.meeting.minX - 600, y: desk.meeting.minY))
        let over = try require(editor.shapeContext.frame(of: main))
        try desk.drag(note, to: CGPoint(x: over.midX, y: over.maxY - 8), release: false)
        expectEqual([editor.makesOnDrop, editor.hintedShapeID == main], [false, true])
        desk.desk.h.release()
        desk.desk.h.wait(400)
        expectEqual(editor.document.shapes.filter { $0.kind == Subboard.kind }.count, 0)
        expect(editor.document[main]?.typed(as: SkillFile.self)?.props.text.contains("<!--pull:") == true, editor.document[main]?.typed(as: SkillFile.self)?.props.text ?? "")
    },
    test("a block drawn on empty hours, double-clicked there or made of a note let go there is named as it lands; Escape takes an empty one back") {
        let desk = try BlockDesk(), editor = desk.editor
        @MainActor func boards() -> [ShapeID] { editor.document.shapes.filter { $0.kind == Subboard.kind }.map(\.id) }
        @MainActor func draw(_ from: Double, _ to: Double) {
            desk.desk.h.press(at: desk.desk.h.view(desk.at(from)))
            desk.desk.h.drag(to: desk.desk.h.view(desk.at((from + to) / 2)))
            desk.desk.h.drag(to: desk.desk.h.view(desk.at(to)))
            desk.desk.h.release()
        }
        let last = editor.undoHistory.undoName
        draw(16, 17.5)
        let drawn = try require(boards().first)
        expectEqual(editor.editingShapeID, drawn)
        try desk.name("Writing")
        expectEqual(desk.slot(drawn), Slot("16:00-17:30"))
        expectEqual(editor.document[drawn]?[TitleProperty.self], "Writing")
        editor.undo()
        expectEqual(boards(), [], "one step, its name with it")
        expectEqual(editor.undoHistory.undoName, last)

        draw(16, 17.5)
        try desk.escape()
        expectEqual(boards(), [])
        expect(editor.undoHistory.undoName == last && editor.editingShapeID == nil)
        draw(16, 17.5)
        try desk.field().insertText("Read", replacementRange: NSRange(location: 0, length: 0))
        try desk.escape()
        expectEqual(editor.document[try require(boards().first)]?[TitleProperty.self], "Read", "a name typed stays")
        editor.undo()

        desk.desk.h.click(at: desk.desk.h.view(desk.at(12.2)))
        desk.desk.h.click(at: desk.desk.h.view(desk.at(12.2)), clickCount: 2)
        let clicked = try require(boards().first)
        expectEqual(desk.slot(clicked), Slot("12:00-13:00"))
        try desk.name("Lunch")
        editor.undo()

        let note = desk.note("Ask sam", CGPoint(x: desk.meeting.maxX + 300, y: desk.meeting.minY))
        try desk.drag(note, to: desk.at(13.25))
        let round = try require(boards().first)
        expectEqual(desk.slot(round), Slot("13:15-14:00"), "till the meeting")
        expectEqual(desk.inside(round), [note])
        try desk.escape()
        expectEqual(boards(), [round], "it holds the note")
        editor.undo()
        expectEqual(boards(), [])
        expect(editor.document[note] != nil)
    },
    test("a board and a pull request put on a calendar have an event each and that calendar's color; no script puts one on") {
        let desk = try BlockDesk(), editor = desk.editor
        let block = try desk.press()
        try desk.name("Write the memo")
        let pull = desk.pull(431, CGPoint(x: desk.meeting.maxX + 300, y: desk.meeting.minY))
        try desk.drag(pull, to: desk.at(12))
        let edges = try [block, pull].map { id in
            let frame = try require(editor.shapeContext.frame(of: id))
            return desk.desk.h.view(CGPoint(x: frame.minX + 2, y: frame.midY))
        }
        @MainActor func colors() -> [NSColor?] {
            let picture = renderBitmap(editor, size: CGSize(width: 1400, height: 900))
            return edges.map { picture.colorAt(x: Int($0.x), y: Int($0.y))?.usingColorSpace(.deviceRGB) }
        }
        editor.selection = nil
        let plain = colors()
        for id in [block, pull] {
            _ = try? drawnInProcess("\(id == block ? "subboard" : "pull-request") #\(id) on-calendar: {\"block\": \"\(id)\", \"calendar\": \"w\"}", on: editor)
            expect(editor.document[id]?[OnCalendarProperty.self] == nil, "a script can't")
        }
        let work = try require(desk.desk.source.calendars.first)
        editor.calendar!.putOn(work, [block, pull])
        expectEqual(editor.undoHistory.undoName, "Put on Calendar")
        desk.desk.settle { desk.desk.source.events.count == 3 && !desk.desk.hub.isAtWork }
        let made = desk.desk.source.events.filter { $0.key != EventKey("webhooks") }.sorted { $0.start < $1.start }
        expectEqual(made.map { $0.start.timeIntervalSince(dayStart) / 3600 }, [12, 16])
        expectEqual(made.last?.title, "Write the memo")
        expect(made.first?.title.contains("431") == true, made.first?.title ?? "")
        expectEqual(editor.document.shapes.filter { $0.kind == MeetingCard.kind }.count, 1, "neither is a meeting too")
        editor.selection = nil
        for (before, now) in zip(plain, colors()) {
            let now = try require(now)
            expect(before != now && now.blueComponent > now.redComponent + 0.3, "\(now)")
        }
        editor.transact { $0.update(pull) { $0[SlotProperty.self] = Slot("11:00-12:00") } }
        desk.desk.settle { desk.desk.source.writes.count == 3 && !desk.desk.hub.isAtWork }
        editor.undoHistory.seal()
        editor.transact("Delete") { $0.delete([block, pull]) }
        desk.desk.settle { desk.desk.source.events.count == 1 && !desk.desk.hub.isAtWork }
        expectEqual(desk.desk.source.events.map(\.title), ["Webhooks design"])
    },
    test("a note let go on a meeting or a block goes in that, and a frame lies on the hours as it did") {
        let desk = try BlockDesk()
        let block = try desk.press()
        try desk.name("Reviews")
        let right = desk.meeting.maxX + 300, note = desk.note("Ask sam", CGPoint(x: right, y: desk.meeting.minY))
        expectEqual(try desk.drag(note, to: desk.at(16.25)), block)
        expectEqual(desk.inside(block), [note])
        let frame = desk.add(AnyShapeRecord(ShapeRecord(Frame(frame: CGRect(x: right, y: desk.meeting.minY, width: 300, height: 60)))))
        try desk.drag(frame, to: desk.at(12))
        expectEqual(desk.editor.document.shapes.filter { $0.kind == Subboard.kind }.count, 1)
        expect(desk.editor.document[frame]?.container == nil)
    },
    test("a board put down at a time has it before its name is typed, and is named and undone as one step") {
        let desk = try BlockDesk()
        let before = desk.editor.file
        let block = try desk.press()
        expectEqual(desk.slot(block), Slot("16:00-17:00"))
        expectEqual(desk.editor.shapeContext.frame(of: block)?.minX, desk.meeting.minX, "in the lane")
        try desk.name("Reviews")
        expectEqual(desk.editor.document[block]?[TitleProperty.self], "Reviews")
        expectEqual(desk.slot(block), Slot("16:00-17:00"))
        desk.editor.undo()
        if desk.editor.document[block] != nil { desk.editor.undo() }
        expectEqual(desk.editor.document[block], nil)
        expectEqual(desk.editor.file.everyBoard.count, before.everyBoard.count)
        desk.editor.redo()
        expectEqual(desk.slot(block), Slot("16:00-17:00"), "and made again")
    },
    test("a planned pull request, a note and another board go in, lose their times, and are what the card says; out again, clear of the hours") {
        let desk = try BlockDesk()
        let block = try desk.press()
        try desk.name("Reviews")
        let right = desk.meeting.maxX + 300
        let pull = desk.pull(431, CGPoint(x: right, y: desk.meeting.minY)), note = desk.note("Ask sam", CGPoint(x: right, y: desk.meeting.minY + 200))
        let other = desk.add(AnyShapeRecord(ShapeRecord(Subboard(frame: CGRect(x: right + 300, y: desk.meeting.minY, width: 240, height: 160)))))
        expectEqual(try desk.drag(pull, to: desk.at(12)), nil, "nothing is there to take it")
        expect(desk.slot(pull) != nil, "planned for noon")
        for id in [pull, note, other] {
            expectEqual(try desk.drag(id, to: desk.at(16.25)), block)
            expectEqual(desk.editor.selectedShapeIDs, [block])
            expectEqual(desk.slot(id), nil)
        }
        expectEqual(Set(desk.inside(block)), [pull, note, other])
        let frames = [pull, note, other].compactMap { desk.editor.frame(inFile: $0) }
        expect(zip(frames, frames.dropFirst()).allSatisfy { $0.maxX < $1.minX }, "in a row, in the order they went: \(frames)")
        let said = desk.editor.accessibleDescription(of: block)?.value ?? ""
        expect(said.hasSuffix("#431. Ask sam. 1 more"), said)
        desk.editor.transact { $0.update(block) { $0[SlotProperty.self] = Slot("16:00-18:00") } }
        let all = desk.editor.accessibleDescription(of: block)?.value ?? ""
        expect(all.contains("#431") && all.hasSuffix("Ask sam. Untitled Subboard"), all)
        desk.editor.undo()
        expectEqual(desk.slot(block), Slot("16:00-17:00"), "its own time stays")

        desk.editor.undo()
        expectEqual(Set(desk.inside(block)), [pull, note])
        expect(desk.editor.document[other] != nil)
        desk.editor.redo()
        desk.editor.showBoard(BoardID(owner: block))
        desk.editor.selectedShapeIDs = [pull]
        let frame = try require(desk.editor.frame(inFile: pull))
        desk.editor.camera = Camera(origin: CGPoint(x: frame.minX - 100, y: frame.minY - 100), zoom: 1)
        let menu = try require(desk.desk.h.secondaryClick(at: desk.desk.h.view(CGPoint(x: frame.midX, y: frame.maxY - 10))))
        try menu.choose("Move To", try require(menu.item(withTitle: "Move To")?.submenu?.items.map(\.title).last))
        let landed = try require(desk.editor.document[pull]?.box), card = try require(desk.editor.shapeContext.frame(of: block))
        expect(landed.minX > card.maxX, "\(landed) right of \(card)")
        expectEqual(desk.slot(pull), nil, "beside the hours, not on them")
    },
    test("what stayed on the day isn't on the card, though an arrow from what went in reaches it") {
        let desk = try BlockDesk()
        let block = try desk.press()
        try desk.name("Reviews")
        let right = desk.meeting.maxX + 300
        let pull = desk.pull(431, CGPoint(x: right, y: desk.meeting.minY)), note = desk.note("Ask sam", CGPoint(x: right, y: desk.meeting.minY + 200))
        _ = desk.add(AnyShapeRecord(ShapeRecord(Arrow(start: bound(pull), end: bound(note)))))
        expectEqual(try desk.drag(pull, to: desk.at(16.25)), block)
        expect(desk.inside(block).count > 1, "a pill stands for the note there")
        expect(desk.editor.document[note] != nil)
        let said = desk.editor.accessibleDescription(of: block)?.value ?? ""
        expect(said.contains("#431") && !said.contains("Ask sam") && !said.contains("more"), said)
    },
    test("dropped on a meeting, it goes in with what it holds, its own size again and with no time") {
        let desk = try BlockDesk()
        let block = try desk.press()
        try desk.name("Reviews")
        let note = desk.note("Ask sam", CGPoint(x: desk.meeting.maxX + 300, y: desk.meeting.minY))
        try desk.drag(note, to: desk.at(16.25))
        let card = try require(desk.editor.document.shapes.first { $0.kind == MeetingCard.kind }).id
        expectEqual(try desk.drag(block, to: desk.at(14.5)), card)
        expect(desk.inside(card).contains(block))
        expectEqual(desk.inside(block), [note])
        expectEqual(desk.slot(block), nil)
        expectEqual(desk.editor.frame(inFile: block)?.size, Subboard.defaultSize)
        desk.editor.undo()
        expectEqual(desk.slot(block), Slot("16:00-17:00"))
        expectEqual(desk.inside(block), [note])
    },
    test("a frame put down over it holds it from then on, at the time it had") {
        let desk = try BlockDesk()
        let block = try desk.press()
        try desk.name("Reviews")
        let card = try require(desk.editor.shapeContext.frame(of: block))
        let frame = desk.add(AnyShapeRecord(ShapeRecord(Frame(frame: CGRect(x: desk.meeting.maxX + 200, y: desk.meeting.minY, width: 460, height: 300)))))
        let from = try require(desk.editor.document[frame]?.box), to = CGPoint(x: card.minX - 40, y: card.minY + 25)
        desk.editor.selectedShapeIDs = [frame]
        let grip = CGPoint(x: from.minX + 200, y: from.maxY - 30)
        desk.desk.h.press(at: desk.desk.h.view(grip))
        desk.desk.h.drag(to: desk.desk.h.view(CGPoint(x: grip.x - 60, y: grip.y + 20)))
        desk.desk.h.drag(to: desk.desk.h.view(grip + (to - from.origin)))
        desk.desk.h.release()
        desk.desk.h.wait(400)
        expectEqual(desk.editor.document[block]?.container, frame)
        expectEqual(desk.slot(block), Slot("16:00-17:00"))
        expectEqual(desk.editor.shapeContext.frame(of: block), card)
    },
    test("while a card would take what's dragged no time is outlined for it; with ⌘ held it's laid down there, and one is") {
        let desk = try BlockDesk()
        let block = try desk.press()
        try desk.name("Reviews")
        let note = desk.pull(431, CGPoint(x: desk.meeting.maxX + 300, y: desk.meeting.minY))
        let card = try require(desk.editor.shapeContext.frame(of: block)), beside = desk.desk.h.view(CGPoint(x: card.maxX + 60, y: card.midY))
        @MainActor func wash() -> NSColor? { renderBitmap(desk.editor, size: CGSize(width: 1400, height: 900)).colorAt(x: Int(beside.x), y: Int(beside.y)) }
        let plain = wash()
        expectEqual(try desk.drag(note, to: desk.at(16.25), byItsEnd: true, release: false), block)
        expectEqual(wash(), plain, "nothing beside the card")
        desk.desk.h.hold(.command)
        expectEqual(desk.editor.dropTargetID, nil)
        expect(wash() != plain, "outlined beside it")
        desk.desk.h.hold([])
        desk.desk.h.wait(400)
        expectEqual(desk.editor.dropTargetID, block)
        desk.desk.h.escape()
        desk.desk.h.release()
        expectEqual(desk.inside(block), [])
        expect(desk.editor.document[note] != nil)
    },
])
