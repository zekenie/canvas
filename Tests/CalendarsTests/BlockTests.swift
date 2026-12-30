import Calendars
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Scheduling
import TestKit
import Titles

@MainActor private let monday = Week.monday

/// Something with a name, a time and a board of its own, as a subboard on a day is.
struct Parcel: BoxShapeProps {
    static let kind: ShapeKind = "parcel"
    static let properties = Properties<Parcel> { Property("frame", \.frame).required() }
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
    init() { self.init(.zero) }
}
private struct ParcelDefinition {}
extension ParcelDefinition: BoardOwning { func render(_: ShapeRecord<Parcel>, in _: RenderContext) {} }
extension ParcelDefinition: SlotSized { func unscheduledSize(of _: ShapeRecord<Parcel>, in _: ShapeContext) -> CGSize { CGSize(width: 240, height: 132) } }
struct ParcelPlugin: CanvasPlugin {
    var id: PluginID { "test-parcel" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(ParcelDefinition()) { parcel in
            parcel.schedulable()
            parcel.title(pill: false)
        }
    }
}

extension CalendarWorld {
    /// A block at some times of a day.
    func block(_ name: String?, _ times: String, day: CivilDay = Week.monday, of board: EditorHarness) -> ShapeID {
        let id = ShapeID(), there = board.editor.calendar!.board(of: day)!, origin = board.editor.hours(on: there)!.frame(of: Slot(times)!).origin
        board.editor.transact(on: there, "Add Block") { transaction in
            var record = AnyShapeRecord(ShapeRecord(id: id, Parcel(CGRect(origin: origin, size: CGSize(width: 240, height: 132)))))
            record[SlotProperty.self] = Slot(times)
            record[TitleProperty.self] = name
            transaction.insert(record)
        }
        return id
    }

    /// One on the Work calendar, and its event made.
    func blockOnWork(_ name: String?, _ times: String, day: CivilDay = Week.monday, of board: EditorHarness) -> ShapeID {
        let id = block(name, times, day: day, of: board)
        board.editor.calendar!.putOn(Week.work, [id])
        settle()
        return id
    }

    /// The calendar's events, as it lists them.
    var listed: [String] { source.events.map(Week.listing).sorted() }

    /// What a block says: its name, its calendar if it's on one, its day and its time.
    func says(_ id: ShapeID, in board: EditorHarness) -> String? {
        guard let record = board.file.record(id), let there = board.file.board(containing: id) else { return nil }
        let day = board.editor.calendar!.day(of: there).map { "\($0 - Week.monday)" } ?? "?"
        return [record[TitleProperty.self] ?? "-", board.editor.calendar!.calendar(of: id)?.name, day, record[SlotProperty.self]?.text].compactMap { $0 }.joined(separator: " ")
    }

    func edit(_ id: ShapeID, in board: EditorHarness, _ name: String = "Edit", _ change: (inout AnyShapeRecord) -> Void) {
        board.editor.transact(on: board.file.board(containing: id)!, name) { $0.update(id, change) }
        settle()
    }
}

@MainActor let blockTests = Suite("A block put on a calendar", [
    test("It has one event there, which is no meeting here; undo takes it off the calendar, and redo puts it back") {
        let world = try CalendarWorld()
        let board = world.open(world.file())
        let id = world.block("Write the memo", "14:00-15:30", of: board)
        world.settle()
        expectEqual(world.listed, [], "a block is only the file's till it's put on one")
        board.editor.calendar!.putOn(Week.work, [id])
        expectEqual(board.editor.undoHistory.undoName, "Put on Calendar")
        world.settle()
        expectEqual(world.listed, ["Write the memo Work 0 14:00-15:30"])
        expectEqual(world.says(id, in: board), "Write the memo Work 0 14:00-15:30")
        expectEqual(world.day(monday, of: board), [])
        expectEqual(board.editor.undoHistory.undoName, "Put on Calendar", "what comes of it is no step")
        board.editor.undo()
        world.settle()
        expectEqual(world.listed, [])
        expectEqual(world.says(id, in: board), "Write the memo 0 14:00-15:30")
        board.editor.redo()
        world.settle()
        expectEqual(world.listed, ["Write the memo Work 0 14:00-15:30"])
        board.editor.calendar!.takeOff([id])
        world.settle()
        expectEqual(world.listed, [])
        expectEqual(world.source.writes.count, 4)
    },
    test("Opened again the file asks for nothing, and another file of the day shows the event as a meeting") {
        let world = try CalendarWorld()
        let board = world.open(world.file())
        _ = world.blockOnWork("Memo", "14:00-15:00", of: board)
        let file = board.file
        world.close(board)
        let again = world.open(file)
        expectEqual(again.file, file)
        expectEqual(world.day(monday, of: again), [])
        let other = world.open(world.file())
        expectEqual(world.day(monday, of: other), ["Memo 14:00-15:00"])
        expectEqual(world.source.writes.count, 1)
    },
    test("Moved here it's moved there, and moved there it's moved here, to another day too, with its board and no step to undo") {
        let world = try CalendarWorld()
        let board = world.open(world.file(days: 3))
        let id = world.blockOnWork("Memo", "14:00-15:00", of: board)
        let note = world.put(on: id, of: board)
        world.edit(id, in: board) { $0[SlotProperty.self] = Slot("09:00-10:00") }
        expectEqual(world.listed, ["Memo Work 0 09:00-10:00"])
        let step = board.editor.undoHistory.undoName
        world.change { $0.events[0].start = Week.at(monday + 2, "11:00"); $0.events[0].end = Week.at(monday + 2, "12:15") }
        expectEqual(world.says(id, in: board), "Memo Work 2 11:00-12:15")
        expectEqual(board.file.board(containing: note), BoardID(owner: id))
        expectEqual(board.editor.undoHistory.undoName, step)
        expectEqual(world.source.writes.count, 2, "the calendar isn't told what it said")
    },
    test("Its name goes once it has been left alone a moment, not a letter at a time") {
        let world = try CalendarWorld()
        let board = world.open(world.file())
        let id = world.blockOnWork(nil, "14:00-15:00", of: board)
        expectEqual(world.listed, ["Untitled Work 0 14:00-15:00"])
        for name in ["M", "Me", "Mem", "Memo"] {
            board.editor.transact { $0.update(id) { $0[TitleProperty.self] = name } }
            world.pass(0.2)
        }
        expectEqual(world.source.writes.count, 1)
        world.pass(1)
        world.settle()
        expectEqual(world.listed, ["Memo Work 0 14:00-15:00"])
        expectEqual(world.source.writes.count, 2)
        world.change { $0.events[0].title = "Memo for Sam" }
        expectEqual(world.says(id, in: board), "Memo for Sam Work 0 14:00-15:00")
    },
    test("Deleted, its event goes, and undo puts both back; its event deleted, the block stays, off the calendar") {
        let world = try CalendarWorld()
        let board = world.open(world.file())
        let id = world.blockOnWork("Memo", "14:00-15:00", of: board)
        board.editor.transact("Delete") { $0.delete([id]) }
        world.settle()
        expectEqual(world.listed, [])
        board.editor.undo()
        world.settle()
        expectEqual(world.listed, ["Memo Work 0 14:00-15:00"])
        world.change([])
        expectEqual(world.says(id, in: board), "Memo 0 14:00-15:00")
        expectEqual(world.listed, [])
    },
    test("Deleted and undone before the calendar has answered, it has one event") {
        let world = try CalendarWorld()
        let board = world.open(world.file())
        let id = world.blockOnWork("Memo", "14:00-15:00", of: board)
        board.editor.transact("Delete") { $0.delete([id]) }
        for _ in 0..<3 { world.pass(0.01) }
        board.editor.undo()
        world.settle()
        world.settle()
        expectEqual(world.listed, ["Memo Work 0 14:00-15:00"])
        expectEqual(world.says(id, in: board), "Memo Work 0 14:00-15:00")
    },
    test("A copy is on no calendar, and one taken off the hours comes off it, each in the step that did it") {
        let world = try CalendarWorld()
        let board = world.open(world.file())
        let id = world.blockOnWork("Memo", "14:00-15:00", of: board), copy = ShapeID()
        board.editor.undoHistory.group("Duplicate") {
            board.editor.transact { transaction in
                var record = board.file.record(id)!
                record = record.copy(as: copy)
                transaction.insert(record)
            }
        }
        expectEqual(board.file.record(copy)?[OnCalendarProperty.self], nil)
        world.settle()
        expectEqual(world.listed.count, 1)
        board.editor.undoHistory.group("Unschedule") { board.editor.transact { $0.update(id) { $0[SlotProperty.self] = nil } } }
        expectEqual(board.file.record(id)?[OnCalendarProperty.self], nil)
        world.settle()
        expectEqual(world.listed, [])
        board.editor.undo()
        world.settle()
        expectEqual(world.listed, ["Memo Work 0 14:00-15:00"])
    },
    test("Made all day it comes off the calendar where it is, and the event is a meeting") {
        let world = try CalendarWorld()
        let board = world.open(world.file())
        let id = world.blockOnWork("Memo", "14:00-15:00", of: board)
        world.change { $0.events[0].isAllDay = true; $0.events[0].start = monday.start(in: Week.zone); $0.events[0].end = (monday + 1).start(in: Week.zone) }
        expectEqual(world.says(id, in: board), "Memo 0 14:00-15:00")
        expectEqual(world.day(monday, of: board), ["Memo all day"])
        expectEqual(world.source.writes.count, 1)
    },
    test("With somebody asked to it, it stays where the calendar has it, and its board is still the person's") {
        let world = try CalendarWorld()
        let board = world.open(world.file())
        let id = world.blockOnWork("Memo", "14:00-15:00", of: board)
        world.change { $0.events[0].people = [EventPerson(name: "Sam Okafor", answer: .waiting)] }
        expect(board.editor.isReadOnly(id))
        expect(!board.editor.isReadOnly(board: BoardID(owner: id)))
        expectEqual(board.editor.calendar!.canPutOn([id]), [])
        world.edit(id, in: board) { $0[SlotProperty.self] = Slot("09:00-10:00") }
        expectEqual(world.says(id, in: board), "Memo Work 0 14:00-15:00")
        world.change { $0.events[0].start = Week.at(monday, "16:00"); $0.events[0].end = Week.at(monday, "17:00") }
        expectEqual(world.says(id, in: board), "Memo Work 0 16:00-17:00")
        world.change { $0.events[0].people = [] }
        expect(!board.editor.isReadOnly(id))
        expectEqual(world.source.writes.count, 1)
    },
    test("A calendar that won't take one says so once, and the block stays as it was; put on another, it's forgotten") {
        let world = try CalendarWorld()
        let board = world.open(world.file())
        world.source.refuses = true
        let id = world.blockOnWork("Memo", "14:00-15:00", of: board)
        expectEqual(world.says(id, in: board), "Memo 0 14:00-15:00")
        expectEqual(board.editor.calendar!.trouble(of: id), "Work didn’t take it")
        world.settleWithin()
        expectEqual(world.source.writes.count, 1)
        world.source.refuses = false
        board.editor.calendar!.putOn(Week.home, [id])
        world.settle()
        expectEqual(board.editor.calendar!.trouble(of: id), nil)
        expectEqual(world.listed, ["Memo Home 0 14:00-15:00"])
        world.source.refuses = true
        world.edit(id, in: board) { $0[SlotProperty.self] = Slot("09:00-10:00") }
        expectEqual(board.editor.calendar!.trouble(of: id), "Home didn’t take the change")
        world.settleWithin()
        expectEqual(world.source.writes.count, 3, "it isn't asked again")
        expectEqual(world.says(id, in: board), "Memo Home 0 09:00-10:00")
    },
    test("An event that's called something else on its server by the next reading is still the block's") {
        let world = try CalendarWorld()
        world.source.renames = true
        let board = world.open(world.file())
        let id = world.blockOnWork("Memo", "14:00-15:00", of: board)
        world.edit(id, in: board) { $0[SlotProperty.self] = Slot("09:00-10:00") }
        world.settle()
        expectEqual(world.listed, ["Memo Work 0 09:00-10:00"])
        expectEqual(world.day(monday, of: board), [])
    },
    test("Closed before the calendar answered, the file knows its event when it's opened again") {
        let gate = Gate()
        let world = try CalendarWorld { SlowCalendar($0, gate) }
        let board = world.open(world.file())
        let id = world.block("Memo", "14:00-15:00", of: board)
        world.settle()
        gate.isShut = true
        board.editor.calendar!.putOn(Week.work, [id])
        spinRunLoop(until: { world.pass(0.05); return !world.source.writes.isEmpty })
        let file = board.file
        expectEqual(file[BlockLinksProperty.self].map(\.event), [nil])
        world.close(board)
        gate.isShut = false
        spinRunLoop(until: { !world.hub.isAtWork })
        let again = world.open(file)
        world.settle()
        expectEqual(world.listed, ["Memo Work 0 14:00-15:00"])
        expectEqual(again.file[BlockLinksProperty.self].map(\.event), ["made 1"])
        expectEqual(world.day(monday, of: again), [])
        expectEqual(world.source.writes.count, 1)
    },
    test("A day that's over can't have one put on, and a meeting, or what has no time, never can") {
        let world = try CalendarWorld([Week.event("Standup", monday, "09:30-09:45")], now: Week.at(monday + 1, "08:00"))
        let board = world.open(world.file(days: 3))
        let past = world.block("Past", "14:00-15:00", of: board), next = world.block("Next", "14:00-15:00", day: monday + 1, of: board)
        let loose = world.put(on: CalendarID.day(monday + 1), of: board)
        expectEqual(board.editor.calendar!.canPutOn([past, next, loose, world.meeting("standup")]), [next])
    },
    test("What anybody else puts on a day's hours is on no calendar, and one on a calendar is followed when they move it") {
        let world = try CalendarWorld()
        let board = world.open(world.file())
        let id = world.blockOnWork("Memo", "14:00-15:00", of: board)
        board.editor.transact("Move") { transaction in
            transaction.byAgent = true
            transaction.update(id) { $0[SlotProperty.self] = Slot("10:00-11:00") }
        }
        world.settle()
        expectEqual(world.listed, ["Memo Work 0 10:00-11:00"])
    },
    test("Changed at random here and there, undone and redone, each block on a calendar has one event, which says what it does") {
        for seed in 1...12 {
            var dice = Dice(seed)
            let world = try CalendarWorld()
            world.source.renames = seed.isMultiple(of: 3)
            let board = world.open(world.file(days: 3)), editor = board.editor
            var ids: [ShapeID] = []
            @MainActor func there() -> [ShapeID] { ids.filter { board.file.record($0) != nil } }
            for step in 0..<24 {
                switch dice.roll(12) {
                case 0, 1:
                    let id = world.block("Block \(step)", dice.slot().text, day: monday + dice.roll(3), of: board)
                    editor.calendar!.putOn(dice.pick([Week.work, Week.home])!, [id])
                    ids.append(id)
                case 2: if let id = dice.pick(there()) { editor.transact("Delete") { $0.delete(inFile: [id]) } }
                case 3: if let id = dice.pick(there()) { let slot = dice.slot(); editor.transact("Move") { $0.update(inFile: id) { $0[SlotProperty.self] = slot } } }
                case 4: if let id = dice.pick(there()) { editor.transact("Rename") { $0.update(inFile: id) { $0[TitleProperty.self] = "Mine \(step)" } } }
                case 5: if let id = dice.pick(there()) { editor.calendar!.putOn(dice.pick([Week.work, Week.home])!, [id]) }
                case 6: if let id = dice.pick(there()) { editor.calendar!.takeOff([id]) }
                case 7: editor.undo()
                case 8: editor.redo()
                case 9: if !world.source.events.isEmpty { world.source.events.remove(at: dice.roll(world.source.events.count)) }
                case 10:
                    if !world.source.events.isEmpty {
                        let slot = dice.slot(), day = monday + dice.roll(3), index = dice.roll(world.source.events.count)
                        var events = world.source.events
                        events[index].start = day.start(in: Week.zone).addingTimeInterval(Double(slot.start) * 60)
                        events[index].end = events[index].start.addingTimeInterval(Double(slot.minutes) * 60)
                        world.source.events = events
                    }
                default: if !world.source.events.isEmpty { world.source.events[dice.roll(world.source.events.count)].title = "Theirs \(step)" }
                }
                if dice.roll(2) == 0 { world.pass(Double(dice.roll(20)) / 10) } else { world.settle() }
            }
            world.pass(2)
            world.settle()
            world.pass(2)
            world.settle()
            let on = there().filter { editor.calendar!.calendar(of: $0) != nil }.map { world.says($0, in: board)! }.sorted()
            expectEqual(world.listed, on, "seed \(seed)")
            expectEqual((0..<3).flatMap { world.day(monday + $0, of: board) }, [], "seed \(seed): none is a meeting too")
            world.close(board)
        }
    },
])

@MainActor let calendarFileWriteTests = Suite("A pretend calendar's file is written to", [
    test("An event made, changed and removed is in the file after, and the rest of it as it was") {
        let folder = FileManager.default.temporaryDirectory.appending(path: "calendar-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appending(path: "calendar.json")
        try Data("""
        {"calendars": [{"title": "Work", "color": "#1BADF8"}, {"title": "Team", "color": "#CC73E1", "shared": true}],
         "from": "2026-12-28", "events": [{"title": "Standup", "day": 0, "time": "09:30-09:45", "calendar": "Work"}]}
        """.utf8).write(to: path)
        let zone = Week.zone, now = Week.at(Week.monday, "08:00")
        let calendar = CalendarFile(path, clock: { now }, zone: { zone })
        @MainActor func read() -> CalendarReading? {
            var reading: CalendarReading?
            let task = Task { @MainActor in reading = await calendar.reading(from: Week.monday.start(in: zone), to: (Week.monday + 3).start(in: zone), also: [], hiding: []) ?? nil; return true }
            var isDone = false
            Task { @MainActor in _ = await task.value; isDone = true }
            spinRunLoop(until: { isDone })
            return reading
        }
        @MainActor func write(_ change: CalendarChange) -> CalendarAnswer? {
            var answer: CalendarAnswer?
            Task { @MainActor in answer = await calendar.write(change) }
            spinRunLoop(until: { answer != nil })
            return answer
        }
        let first = try require(read())
        let work = try require(first.calendars.first { $0.title == "Work" }), team = try require(first.calendars.first { $0.title == "Team" })
        expectEqual([work.isWritable, team.isWritable], [true, false])
        let words = EventWords(calendar: work.id, title: "Memo", start: Week.at(Week.monday, "14:00"), end: Week.at(Week.monday, "15:00"))
        guard case .done(let made?) = write(.make(words)) else { return expect(false, "it wasn't made") }
        expectEqual(read()?.events.map(\.title).sorted(), ["Memo", "Standup"])
        var later = words
        (later.title, later.start, later.end) = ("Memo two", Week.at(Week.monday + 1, "09:00"), Week.at(Week.monday + 1, "10:30"))
        expectEqual(write(.change(made, from: later, to: words)), .stale, "it isn't as that says")
        expectEqual(write(.change(made, from: words, to: later)), .done(made))
        let event = try require(read()?.events.first { $0.key == made })
        expectEqual(EventWords(event), later)
        var elsewhere = words
        elsewhere.calendar = team.id
        expectEqual(write(.make(elsewhere)), .refused)
        expectEqual(write(.remove(made, from: later)), .done(nil))
        expectEqual(read()?.events.map(\.title), ["Standup"])
    },
])
