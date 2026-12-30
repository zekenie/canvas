import AppKit
import Calendars
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
@_spi(Host) import CanvasUI
import Foundation
import Geometry
import GitHub
import LanguageModels
import ShippedTesting
import Scheduling
import Selection
import SkillTesting
import TestKit
import TextEditing
import Titles

// The Calendar kit as shipped: a file of a day or a week made as File ▸ New makes it, on the whole product's registry, following a made-up
// calendar; and what the skills tell agents of one.

private let zone: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()
private let monday = CivilDay("2026-12-28")!

private func meeting(_ title: String, _ day: CivilDay, _ hour: Int, minutes: Int = 60, place: String? = nil) -> CalendarEvent {
    let start = day.start(in: zone).addingTimeInterval(Double(hour) * 3600)
    return CalendarEvent(key: EventKey(title.lowercased()), calendar: CalendarName(id: "w", title: "Work", color: "#1BADF8"), title: title,
                         start: start, end: start.addingTimeInterval(Double(minutes) * 60), place: place)
}

/// A file started from File ▸ New from Calendar ▸ `item`, the Monday at eight, its meetings on it.
@MainActor final class CalendarDesk {
    let source: PretendCalendar
    let hub: CalendarHub
    let h: EditorHarness
    var editor: CanvasEditor { h.editor }

    init(_ item: String, _ events: [CalendarEvent]) throws {
        source = PretendCalendar(calendars: [CalendarName(id: "w", title: "Work", color: "#1BADF8")], events: events)
        let now = monday.start(in: zone).addingTimeInterval(8 * 3600)
        let hub = CalendarHub(source: source, clock: { now }, zone: { zone }, open: { _ in })
        self.hub = hub
        h = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, model: ScriptedLanguageModel(), calendar: hub) }
        let new = try require(editor.registry.newFiles.first { $0.title == item }?.file?())
        editor.start(new)
        editor.viewportDidResize(to: CGSize(width: 1200, height: 800))
        editor.setOnScreen(true)
        settle { !hub.isAtWork && editor.file.everyBoard.contains { board in editor.file[board].shapes.contains { $0.kind == MeetingCard.kind } } }
    }

    func settle(until done: () -> Bool) {
        for _ in 0..<50 where !done() {
            h.scheduler.advance(by: .seconds(1))
            settleRunLoop()
        }
    }

    func run(_ command: String, _ parameters: JSON) throws -> JSON {
        let commands = editor.registry.hostCommands
        return try awaitResult { try await commands.run(command, parameters, self.editor) }
    }
}

private let events = [meeting("Webhooks design", monday, 14, place: "Room 4"), meeting("Standup", monday, 10, minutes: 15)]

/// A row of what a draw answered.
@MainActor private func row(_ answer: JSON) throws -> JSON { try require(answer["changes"]?.arrayValue?.first) }

@MainActor private func box(_ value: JSON?) throws -> CGRect {
    let numbers = try require(value?.arrayValue).flatMap { $0.arrayValue?.compactMap(\.numberValue) ?? [] }
    return CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
}

@MainActor let calendarShippedTests = Suite("The calendar, as shipped", [
    test("today's file is the hours with the meetings on them, and the file on disk has none of what the invitation says") {
        let desk = try CalendarDesk("Today", events)
        expectEqual(desk.editor.document.shapes.compactMap { desk.editor.registry.title(of: $0) }.sorted(), ["Standup", "Webhooks design"])
        expect(desk.editor.kits.contains(CalendarKit.id))
        let text = String(decoding: try BoardCodec(registry: desk.editor.registry).encode(desk.editor.file), as: UTF8.self)
        expect(text.contains("Webhooks design"))
        expect(!text.contains("Room 4"), "where it is stays in the calendar")
    },
    test("a new day, week or sprint opens on what it is of, not where a blank board starts, and saved and opened where nobody has seen it, on the same") {
        try configureBoards(sidebar: true)
        let folder = try scratchFolder("calendar-files")
        defer { try? FileManager.default.removeItem(at: folder) }
        let suite = "CalendarShippedTests-\(UUID().uuidString)", defaults = try require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        @MainActor func expectInView(_ board: BoardDocument, _ what: String) throws {
            board.viewMemory = BoardViewMemory(defaults: defaults)
            board.makeWindowControllers()
            let window = try require(board.windowControllers.first?.window)
            window.setContentSize(CGSize(width: 1300, height: 860))
            window.contentView?.layoutSubtreeIfNeeded()
            settleRunLoop()
            let editor = board.editor
            expect(!editor.boardBounds.isNull)
            expect(editor.camera.toWorld(editor.unobscuredViewport).contains(editor.boardBounds), "\(what): \(editor.camera)")
            let fitted = Camera(fitting: editor.boardBounds, in: editor.unobscuredViewport, inset: CanvasEditor.firstVisitInset, maxZoom: 1)
            expectEqual(editor.camera.zoom, fitted.zoom, "\(what): as close as that lets it be")
            expect(board.focus.canvas?.zoomIndicator.isShowing == false, "\(what): no zoom of anybody's")
        }
        for item in ["Today", "This Week"] {
            let new = try BoardDocument(type: BoardConfiguration.typeIdentifier)
            defer { new.close() }
            let file = try require(new.editor.registry.newFiles.first { $0.title == item }?.file?())
            new.start(file)
            try expectInView(new, item)
            let url = folder.appendingPathComponent("\(item).canvasboard")
            try new.data(ofType: BoardConfiguration.typeIdentifier).write(to: url)
            let again = try BoardDocument(contentsOf: url, ofType: BoardConfiguration.typeIdentifier)
            defer { again.close() }
            try expectInView(again, "\(item), opened")
        }
    },
    test("an agent reads a week's days and meetings, writes on either's board, and can't delete one, move one or make one") {
        let desk = try CalendarDesk("This Week", events)
        let days = try require(try desk.run("query", ["query": "calendar-day"])["rows"]?.arrayValue)
        expectEqual(days.count, 7)
        let meetings = try require(try desk.run("query", ["query": #"calendar-day[title="Mon 28 Dec"] meeting"#])["rows"]?.arrayValue)
        expectEqual(Set(meetings.compactMap { $0["properties"]?["when"]?.stringValue }), ["2026-12-28 14:00-15:00", "2026-12-28 10:00-10:15"])
        expectEqual(try drawnInProcess(#"sticky-note "Lunch with Ana" in "Mon 28 Dec""#, on: desk.editor)["on"]?["title"], "Mon 28 Dec")
        expectEqual(try drawnInProcess(#"sticky-note "Ask Ben" in "Webhooks design""#, on: desk.editor)["on"]?["title"], "Webhooks design")
        expect(try refusedInProcess(#"delete "Webhooks design""#, on: desk.editor).message.contains("can't be deleted"))
        expect(try refusedInProcess(#"delete "Tue 29 Dec""#, on: desk.editor).message.contains("can't be deleted"))
        expect(try refusedInProcess(#"meeting "Retro""#, on: desk.editor).message.contains("no tool places one"))
    },
    test("an agent plans a pull request: its time-slot puts it on the day's hours beside the meeting, and its row says where it landed") {
        for (item, place) in [("Today", ""), ("This Week", #" in "Mon 28 Dec""#)] {
            let desk = try CalendarDesk(item, events)
            let answer = try drawnInProcess(#"pull-request "acme/shop#431""# + place + #" time-slot: "14:30-15:00""#, on: desk.editor)
            let file = desk.editor.file
            let board = try require(file.everyBoard.first { file[$0].shapes.contains { $0.kind == PullRequestCard.kind } })
            let pull = try require(file[board].shapes.first { $0.kind == PullRequestCard.kind })
            let meeting = try require(file[board].shapes.first { desk.editor.registry.title(of: $0) == "Webhooks design" }?.box)
            let at = try box(try row(answer)["at"])
            expectEqual(at, desk.editor.frame(inFile: pull.id))
            expectEqual(at.minY - meeting.minY, HourScale.hour / 2, "half an hour down it")
            expect(at.minX > meeting.maxX, "beside it")
            _ = try drawnInProcess(#"pull-request "acme/shop#431""# + place + " time-slot: null", on: desk.editor)
            expectEqual(desk.editor.file.record(pull.id)?[SlotProperty.self], nil, "and null takes it off")
        }
    },
    test("[on-calendar] finds what the person put on their calendar, and a script that changes one changes its event, as the skill warns") {
        let desk = try CalendarDesk("This Week", events), editor = desk.editor
        @MainActor func made() -> [CalendarEvent] { desk.source.events.filter { $0.key.text.hasPrefix("made") } }
        @MainActor func event(_ until: (CalendarEvent?) -> Bool, _ what: String) {
            desk.settle { !desk.hub.isAtWork && until(made().first) && made().count < 2 }
            expect(until(made().first) && made().count < 2, "\(what): \(made())")
        }
        @MainActor func hour(_ event: CalendarEvent?) -> Double? { event.map { $0.start.timeIntervalSince(monday.start(in: zone)) / 3600 } }
        for name in ["Reviews", "Loose"] { _ = try drawnInProcess(#"subboard "\#(name)" in "Mon 28 Dec" time-slot: "16:00-17:00""#, on: editor) }
        let day = BoardID(owner: CalendarID.day(monday))
        let block = try require(editor.file[day].shapes.first { editor.registry.title(of: $0) == "Reviews" }).id
        editor.calendar!.putOn(try require(desk.source.calendars.first), [block])
        event({ hour($0) == 16 }, "put on by hand")
        let rows = try require(try desk.run("query", ["query": "[on-calendar]"])["rows"]?.arrayValue)
        expectEqual(rows.map { $0["title"]?.stringValue }, ["Reviews"])
        expectEqual(rows.first?["properties"]?["on-calendar"]?["name"], "Work")

        // What the person wrote in the event itself stays through a new time and a new name.
        @MainActor func write(_ change: (inout CalendarEvent) -> Void) throws {
            var all = desk.source.events
            change(&all[try require(all.firstIndex { $0.key.text.hasPrefix("made") })])
            desk.source.events = all
        }
        try write { $0.notes = "Bring the list" }
        _ = try drawnInProcess(#"subboard "Reviews" in "Mon 28 Dec" time-slot: "11:00-12:00""#, on: editor)
        event({ hour($0) == 11 && $0?.notes != nil }, "a new time")
        _ = try drawnInProcess(#"subboard "Reviews" in "Mon 28 Dec" title: "Reading""#, on: editor)
        event({ $0?.title == "Reading" && $0?.notes != nil }, "a new name")

        // Each of these takes the event away, and an undo makes another, without what was in the first.
        for script in ["delete #\(block)", "subboard #\(block) time-slot: null", #"subboard #\#(block) right of "Webhooks design""#] {
            if made().first?.notes == nil { try write { $0.notes = "Bring the list" } }
            event({ $0?.notes != nil }, "before \(script)")
            _ = try drawnInProcess(script, on: editor)
            event({ $0 == nil }, script)
            _ = try desk.run("undo", [:])
            event({ $0?.title == "Reading" && $0?.notes == nil }, "undone: \(script)")
        }
        expectEqual(try refusedInProcess(#"subboard #\#(block) in "Tue 29 Dec""#, on: editor).reason, "several_boards", "no script moves one to another day")

        try write { $0.people = [EventPerson(name: "Ana", answer: .waiting)] }
        desk.settle { editor.file.record(block)?.onCalendar?.hasGuests == true }
        for script in ["delete #\(block)", #"subboard #\#(block) time-slot: "09:00-10:00""#] {
            expectEqual(try refusedInProcess(script, on: editor).reason, "read_only", "somebody is asked to it: \(script)")
        }
        expectEqual(try drawnInProcess(#"sticky-note "Ask Ben" in "Reading""#, on: editor)["on"]?["title"], "Reading", "its board is anybody's")
    },
    test("a time-slot written on a board with no hours is said as dropped, and the row is the card's own size") {
        let desk = try CalendarDesk("This Week", events)
        let answer = try drawnInProcess(#"pull-request "acme/shop#431" time-slot: "14:30-15:00""#, on: desk.editor)
        let pull = try require(desk.editor.file.everyBoard.flatMap { desk.editor.file[$0].shapes }.first { $0.kind == PullRequestCard.kind })
        expectEqual(pull[SlotProperty.self], nil)
        expectEqual(try box(try row(answer)["at"]), desk.editor.frame(inFile: pull.id))
        let warnings = try require(answer["warnings"]?.arrayValue)
        expect(warnings.contains { warning in
            warning["line"]?.numberValue == 1 && warning["attribute"]?.stringValue == "time-slot"
                && warning["message"]?.stringValue?.contains("time-slot: \"14:30-15:00\"") == true
        }, "\(warnings)")
    },
    test("a pull request put down or dragged beside a meeting takes the time the pointer is at, and lies beside it") {
        let desk = try CalendarDesk("Today", events), editor = desk.editor
        let design = try require(editor.document.shapes.first(where: { editor.registry.title(of: $0) == "Webhooks design" })?.box)
        editor.turn(GitHubKit.self, on: true)
        editor.undoHistory.seal()
        editor.camera = Camera(origin: CGPoint(x: 0, y: design.minY - 300), zoom: 1)
        expect(desk.h.key("p"))
        desk.h.click(at: desk.h.view(CGPoint(x: design.maxX + 60, y: design.minY + 45)))
        let id = try require(editor.document.shapes.first(where: { $0.kind == PullRequestCard.kind })).id
        expectEqual(editor.document[id]?[SlotProperty.self], Slot("14:30-15:30"), "before its name is typed")
        let field = try require(editor.makeEditingView()?.view as? TitleField).field
        field.insertText("acme/shop#431", replacementRange: NSRange(location: 0, length: 0))
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expect(try require(editor.document[id]?.box).minX > design.maxX)
        // Off to the right, past everything, it has none; then by a place near its foot, where the pointer says, not its top.
        editor.selectedShapeIDs = []
        @MainActor func drag(from place: (CGRect) -> CGPoint, to point: CGPoint) throws {
            let frame = try require(editor.shapeContext.frame(of: id))
            desk.h.press(at: desk.h.view(place(frame)))
            desk.h.drag(to: desk.h.view(point))
            desk.h.release()
        }
        try drag(from: { CGPoint(x: $0.midX, y: $0.midY) }, to: CGPoint(x: design.maxX + 600, y: design.minY + 100))
        expectEqual(editor.document[id]?[SlotProperty.self], nil)
        editor.selectedShapeIDs = []
        try drag(from: { CGPoint(x: $0.midX, y: $0.maxY - 8) }, to: CGPoint(x: design.minX + 100, y: design.minY + 156))
        expectEqual(editor.document[id]?[SlotProperty.self], Slot("16:00-17:00"))
    },
    test("pull requests taken off the hours onto a board without any are their own size again, in a column by their times") {
        for gathering in [false, true] {
            let desk = try CalendarDesk("Today", events), editor = desk.editor
            var ids: [ShapeID] = []
            for (number, time) in [(3, "16:00-17:00"), (1, "14:00-15:00"), (2, "15:00-16:00")] {
                let before = Set(editor.document.shapes.map(\.id))
                _ = try drawnInProcess(#"pull-request "acme/shop#\#(number)" time-slot: "\#(time)""#, on: editor)
                ids.append(try require(editor.document.shapes.first(where: { !before.contains($0.id) })).id)
            }
            let inside: BoardID
            if gathering {
                let subboard = try require(editor.registry.placement(forTool: ToolID(placing: "subboard")))
                let id = try require(editor.place(subboard.shape(at: .zero), taking: ids))
                inside = BoardID(owner: id)
            } else {
                let meeting = try require(editor.document.shapes.first(where: { editor.registry.title(of: $0) == "Webhooks design" })).id
                editor.transact("Move to") { _ = $0.move(Set(ids), toBoardOwnedBy: meeting) }
                inside = BoardID(owner: meeting)
            }
            let frames = try ids.map { id in
                expectEqual(editor.file.record(id)?[SlotProperty.self], nil)
                return try require(editor.frame(inFile: id))
            }
            let others = editor.file[inside].shapes.filter { !ids.contains($0.id) }.compactMap { editor.frame(inFile: $0.id) }
            let order = [frames[1], frames[2], frames[0]]
            expect(zip(order, order.dropFirst()).allSatisfy { $0.maxY < $1.minY }, "\(gathering): \(frames)")
            expect(frames.allSatisfy { frame in frame.height > 100 && !others.contains { $0.intersects(frame) } }, "\(gathering): \(frames) \(others)")
        }
    },
])
