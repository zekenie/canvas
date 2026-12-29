import Calendars
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Scheduling
import TestKit

@MainActor private let monday = Week.monday
@MainActor private func standup(_ times: String = "09:30-09:45", on day: CivilDay = Week.monday) -> CalendarEvent { Week.event("Standup", day, times) }
@MainActor private func review(_ times: String = "11:00-12:00", on day: CivilDay = Week.monday) -> CalendarEvent { Week.event("Review", day, times) }

@MainActor private func span(_ board: EditorHarness) -> CalendarSpan { board.file[CalendarSpanProperty.self] }

@MainActor let boardTests = Suite("A file that follows the calendar", [
    test("a day's file, first on screen, has its meetings, each with what the calendar says on its board, and nothing to undo") {
        let world = try CalendarWorld([standup(), review(), standup(on: monday + 1)])
        let board = world.open(world.file())
        expectEqual(world.day(monday, of: board), ["Standup 09:30-09:45", "Review 11:00-12:00"])
        for key in ["standup", "review"] {
            let details = CalendarID.details(made: key)
            expectEqual(board.file.board(containing: details), BoardID(owner: world.meeting(key)))
            expectEqual(board.file.record(details)?.box, MeetingLayout.details)
        }
        expect(!board.editor.canUndo)
        expectEqual(span(board).heard.map { $0 <= world.clock.now }, true)
        expectEqual(board.editor.calendar!.event(of: world.meeting("review"))?.key, EventKey("review"))
    },
    test("a week's file has a card for each day, its meetings on the days' boards, and a card that's missing comes back") {
        let world = try CalendarWorld([standup(), review(on: monday + 2)])
        let board = world.open(world.file(days: 5))
        expectEqual(board.file[.root].shapes.reversed().map(\.id), (0..<5).map { CalendarID.day(monday + $0) }, "the table of contents goes front to back")
        expectEqual(world.day(monday + 2, of: board), ["Review 11:00-12:00"])
        expectEqual(board.file.board(containing: world.meeting("review")), BoardID(owner: CalendarID.day(monday + 2)))
        expectEqual(board.editor.calendar!.board(of: monday + 9), nil)
    },
    test("opened again with nothing changed, the file isn't written") {
        let world = try CalendarWorld([standup()])
        let file = world.open(world.file()).file
        world.pass(3600)
        let again = world.open(file)
        expectEqual(again.file, file)
        world.change([standup(), review(on: monday + 3)])
        expectEqual(again.file, file, "nor by a change to another day")
    },
    test("a meeting moved within its day, and one moved to another, keep their boards") {
        let world = try CalendarWorld([standup(), review()])
        let board = world.open(world.file(days: 5))
        let note = world.put(on: world.meeting("review"), of: board)
        let old = board.file.record(world.meeting("standup"))?.box
        world.change([standup("10:30-10:45"), review("14:00-15:00", on: monday + 1)])
        expectEqual(world.day(monday, of: board), ["Standup 10:30-10:45"])
        expectEqual(world.day(monday + 1, of: board), ["Review 14:00-15:00"])
        expect(board.file.record(world.meeting("standup"))?.box != old)
        expectEqual(board.file.board(containing: note), BoardID(owner: world.meeting("review")))
        expectEqual(board.editor.calendar!.meetings(on: monday).first?.props.was, MeetingTime(day: monday, slot: Slot("09:30-09:45")))
    },
    test("a meeting that's moved to another day while its board is shown takes the person with it, and Back leads to that day") {
        let world = try CalendarWorld([review()])
        let board = world.open(world.file(days: 5)), id = world.meeting("review")
        expect(board.editor.showBoard(BoardID(owner: id)))
        world.change([review(on: monday + 1)])
        expectEqual(board.editor.board, BoardID(owner: id))
        expectEqual(board.editor.boardPath, [.root, BoardID(owner: CalendarID.day(monday + 1)), BoardID(owner: id)])
    },
    test("a meeting out of the file's days goes, unless something is on it: then it stays, and says where it went, until it's back") {
        let world = try CalendarWorld([standup(), review()])
        let board = world.open(world.file())
        world.put(on: world.meeting("review"), of: board)
        world.change([standup(on: monday + 7), review(on: monday + 7)])
        expectEqual(world.day(monday, of: board), ["Review 11:00-12:00 moved 2027-01-04"])
        expect(board.file.record(CalendarID.details(made: "standup")) == nil)
        expect(board.editor.calendar!.event(of: world.meeting("review")) == nil)
        world.change([review("16:00-17:00")])
        expectEqual(world.day(monday, of: board), ["Review 16:00-17:00"])
    },
    test("a cancelled one goes too, and stays for a note on its board, an arrow to it, or somebody looking at it") {
        let world = try CalendarWorld([standup(), review(), Week.event("Lunch", monday, "12:00-13:00"), Week.event("Sync", monday, "15:00-15:30")])
        let board = world.open(world.file())
        world.put(on: world.meeting("review"), of: board)
        board.editor.transact("Connect") { $0.insert(ShapeRecord(Link(from: world.meeting("lunch"), to: nil))) }
        expect(board.editor.showBoard(BoardID(owner: world.meeting("sync"))))
        world.change([])
        expectEqual(world.day(monday, of: board), ["Review 11:00-12:00 cancelled", "Lunch 12:00-13:00 cancelled", "Sync 15:00-15:30 cancelled"])
        // Nothing was on it, so it goes as they leave.
        expect(board.editor.showBoard(.root))
        world.settle()
        expectEqual(world.day(monday, of: board), ["Review 11:00-12:00 cancelled", "Lunch 12:00-13:00 cancelled"])
    },
    test("a meeting whose note was deleted stays while an undo would bring the note back") {
        let world = try CalendarWorld([review()])
        let board = world.open(world.file()), id = world.meeting("review")
        let note = world.put(on: id, of: board)
        board.editor.transact(on: BoardID(owner: id), "Delete") { $0.delete([note]) }
        world.change([])
        expectEqual(world.day(monday, of: board), ["Review 11:00-12:00 cancelled"])
        board.editor.undo()
        world.settle()
        expect(board.file.record(note) != nil)
    },
    test("undo and redo take back what the person did, on either side of what the calendar did") {
        let world = try CalendarWorld([standup(), review()])
        let board = world.open(world.file())
        let before = world.put(on: nil, of: board)
        world.change([standup("10:00-10:15"), review()])
        let after = world.put(on: world.meeting("standup"), of: board)
        board.editor.undo()
        board.editor.undo()
        world.settle()
        expect(board.file.record(before) == nil && board.file.record(after) == nil)
        expectEqual(world.day(monday, of: board), ["Standup 10:00-10:15", "Review 11:00-12:00"])
        board.editor.redo()
        board.editor.redo()
        world.settle()
        expectEqual(board.file.board(containing: after), BoardID(owner: world.meeting("standup")))
        expectEqual(world.day(monday, of: board), ["Standup 10:00-10:15", "Review 11:00-12:00"])
    },
    test("what comes in the middle of a drag or a step waits until it's over") {
        let world = try CalendarWorld([standup()])
        let board = world.open(world.file())
        board.press(at: CGPoint(x: 5, y: 5))
        world.change([standup("10:00-10:15")])
        world.pass(5)
        expectEqual(world.day(monday, of: board), ["Standup 09:30-09:45"])
        board.release()
        world.pass(0.5)
        expectEqual(world.day(monday, of: board), ["Standup 10:00-10:15"])
        board.editor.session = IdleSession()
        world.change([standup("10:30-10:45")])
        world.pass(5)
        expectEqual(world.day(monday, of: board), ["Standup 10:00-10:15"])
        board.editor.session = nil
        world.pass(0.5)
        expectEqual(world.day(monday, of: board), ["Standup 10:30-10:45"])
    },
    test("what comes in the middle of typing is taken in, and the typing is one step still") {
        let world = try CalendarWorld([standup()])
        let board = world.open(world.file()), box = world.put(on: nil, of: board)
        @MainActor func type(_ x: CGFloat) { board.editor.transact("Edit", coalescing: "field") { $0.update(box) { $0.box?.origin.x = x } } }
        type(2010)
        world.change([standup("10:00-10:15")])
        type(2020)
        board.editor.undo()
        world.settle()
        expectEqual(board.file.record(box)?.box?.minX, 2000)
        expectEqual(world.day(monday, of: board), ["Standup 10:00-10:15"])
    },
    test("the table of contents lists a day by the hour: a new meeting, and one at another time, goes among the others, and under what's on them") {
        let world = try CalendarWorld([standup(), review("14:00-15:00")])
        let board = world.open(world.file())
        @MainActor func listed() -> [String] {
            board.editor.document.shapes.reversed().map { $0.typed(as: MeetingCard.self)?.props.name ?? "note" }
        }
        expectEqual(listed(), ["Standup", "Review"])
        world.put(on: nil, of: board)
        world.change([standup(), review("14:00-15:00"), Week.event("Lunch", monday, "12:00-13:00")])
        expectEqual(listed(), ["note", "Standup", "Lunch", "Review"])
        world.change([standup(), review("11:00-12:00"), Week.event("Lunch", monday, "12:00-13:00")])
        expectEqual(listed(), ["note", "Standup", "Review", "Lunch"])
        world.change([standup("16:00-16:15"), review("11:00-12:00"), Week.event("Lunch", monday, "12:00-13:00")])
        expectEqual(listed(), ["note", "Review", "Lunch", "Standup"])
        expect(!board.editor.undoHistory.canUndo || board.editor.undoHistory.undoName == "Add")
    },
    test("what somebody planned beside a meeting makes way for it") {
        let world = try CalendarWorld([standup()])
        let board = world.open(world.file())
        let plan = ShapeID(), slot = Slot("11:00-12:00")!
        let place = try require(board.editor.calendar!.hours(on: .root)).places(of: [.init(id: plan, slot: slot, x: 0)])[plan]!
        board.editor.transact("Plan") { transaction in
            var record = AnyShapeRecord(ShapeRecord(id: plan, Plan(CGRect(origin: place, size: CGSize(width: 100, height: 60)))))
            record[SlotProperty.self] = slot
            transaction.insert(record)
        }
        world.change([standup(), review("11:00-12:00")])
        let meeting = try require(board.file.record(world.meeting("review"))?.box), planned = try require(board.file.record(plan)?.box)
        expect(planned.minX >= meeting.maxX, "\(planned) \(meeting)")
        expectEqual(board.file.record(plan)?[SlotProperty.self], slot)
        world.change([standup()])
        expectEqual(board.file.record(plan)?.box?.origin, place)
    },
    test("the time goes a minute at a time while today is on screen, and stands still otherwise") {
        let world = try CalendarWorld([standup()], now: Week.at(monday, "08:00").addingTimeInterval(20))
        let board = world.open(world.file(days: 2)), calendar = board.editor.calendar!
        world.pass(60)
        expectEqual(calendar.minute, 8 * 60 + 1)
        expect(board.editor.showBoard(BoardID(owner: CalendarID.day(monday + 1))))
        world.pass(600)
        expectEqual(calendar.minute, 8 * 60 + 1, "tomorrow has no line of now")
        world.show(board, false)
        expectEqual(board.scheduler.pendingCount, 0, "nothing is waited for in a window nobody sees")
        world.show(board)
        expectEqual(calendar.minute, 8 * 60 + 11)
    },
    test("midnight goes by: today is another day, and the last day's end is the file's last reading") {
        let world = try CalendarWorld([standup(), review(on: monday + 1)], now: Week.at(monday, "23:58"))
        let board = world.open(world.file(days: 2)), calendar = board.editor.calendar!
        expectEqual(calendar.today, monday)
        for _ in 0..<4 { world.pass(60) }
        world.settle()
        expectEqual(calendar.today, monday + 1)
        expect(calendar.isFollowing)
        world.wake(at: Week.at(monday + 1, "23:59"))
        for _ in 0..<3 { world.pass(60) }
        world.settle()
        expect(!calendar.isFollowing)
        expect(try require(span(board).heard) >= (monday + 2).start(in: Week.zone))
        let file = board.file
        world.change([])
        expectEqual(board.file, file, "it's a record from then on")
        expect(calendar.event(of: world.meeting("review")) == nil)
    },
    test("a file closed before its last day was over catches up once, and never again") {
        let world = try CalendarWorld([standup(), review()])
        let file = autoreleasepool {
            let first = world.open(world.file())
            defer { world.close(first) }
            return first.file
        }
        world.source.events = [standup("09:00-09:15"), review()]
        world.clock.now = Week.at(monday + 40, "10:00")
        let later = world.open(file)
        expectEqual(world.day(monday, of: later), ["Standup 09:00-09:15", "Review 11:00-12:00"])
        expect(!later.editor.calendar!.isFollowing)
        let record = later.file
        world.source.events = []
        let last = world.open(record)
        expectEqual(last.file, record)
    },
    test("a Mac that slept or travelled reads again, and the meetings are at the hours of where it is") {
        let world = try CalendarWorld([standup("14:00-15:00")])
        let board = world.open(world.file())
        var west = Calendar(identifier: .gregorian)
        west.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        world.clock.zone = west
        world.hub.timeMoved()
        world.settle()
        expectEqual(world.day(monday, of: board), ["Standup 11:00-12:00"])
    },
    test("a file that isn't of any days, and a copy made to draw a picture, ask for nothing") {
        let world = try CalendarWorld([standup()])
        let board = world.open(CanvasFile())
        expectEqual(board.editor.calendar!.day(of: .root), nil)
        expect(!board.editor.calendar!.isFollowing)
        let copy = CanvasEditor(registry: world.registry, file: world.file(), scheduler: StoppedScheduler())
        copy.viewportDidResize(to: CGSize(width: 400, height: 300))
        copy.setOnScreen(true)
        world.settle()
        expectEqual(world.source.readings, 0)
        expectEqual(copy.file[.root].shapes.count, 0)
    },
    test("a meeting's card that's locked is left as it is, and nothing keeps asking, until it's unlocked") {
        let world = try CalendarWorld([review()])
        let board = world.open(world.file()), id = world.meeting("review")
        world.put(on: id, of: board)
        world.change([])
        board.editor.freeze([id])
        world.settleWithin()
        let held = board.file.record(id)
        world.changeWithin([review("14:00-15:00")])
        expectEqual(board.file.record(id), held)
        expectEqual(world.day(monday, of: board), ["Review 11:00-12:00 cancelled"], "no second card")
        expectEqual(world.refusals.refusals, [])
        board.editor.freeze([id], false)
        world.settleWithin()
        expectEqual(world.day(monday, of: board), ["Review 14:00-15:00"])
    },
    test("a locked one that nothing is on any more stays until it's unlocked, then goes") {
        let world = try CalendarWorld([review()])
        let board = world.open(world.file()), id = world.meeting("review")
        let link = ShapeID()
        board.editor.transact("Connect") { $0.insert(ShapeRecord(id: link, Link(from: id, to: nil))) }
        world.change([])
        board.editor.freeze([id])
        board.editor.transact("Delete") { $0.delete([link]) }
        world.settleWithin()
        expectEqual(world.day(monday, of: board), ["Review 11:00-12:00 cancelled"])
        expectEqual(world.refusals.refusals, [])
        board.editor.freeze([id], false)
        world.settleWithin()
        expectEqual(world.day(monday, of: board), [])
    },
    test("one on the board of something locked is left alone too, and unlocking that brings it back") {
        let world = try CalendarWorld([review()])
        let board = world.open(world.file()), id = world.meeting("review"), pocket = ShapeID()
        world.put(on: id, of: board)
        world.change([])
        board.editor.transact("Add") { $0.insert(ShapeRecord(id: pocket, Pocket(CGRect(x: 900, y: 0, width: 80, height: 80)))) }
        board.editor.transact("Move") { _ = $0.move([id], toBoardOwnedBy: pocket) }
        board.editor.freeze([pocket])
        world.settleWithin()
        world.changeWithin([review("14:00-15:00")])
        expectEqual(board.file.board(containing: id), BoardID(owner: pocket))
        expectEqual(board.file.record(id)?.typed(as: MeetingCard.self)?.props.off, .cancelled)
        expectEqual(world.refusals.refusals, [])
        board.editor.freeze([pocket], false)
        world.settleWithin()
        expectEqual(board.file.board(containing: id), .root)
        expectEqual(world.day(monday, of: board), ["Review 14:00-15:00"])
    },
    test("travel moves a meeting's hours and says nothing of its having moved; one that did move says when it was, by the hours here") {
        let late = Week.event("Handover", monday, "23:00-24:00")
        var overnight = late
        overnight.end = late.start.addingTimeInterval(90 * 60)
        let world = try CalendarWorld([standup("14:00-15:00"), review("11:00-12:00"), overnight, Week.event("Retro", monday, "16:00-17:00")])
        let board = world.open(world.file())
        world.put(on: world.meeting("retro"), of: board)
        world.change([standup("14:00-15:00"), review("12:00-13:00"), overnight])
        world.travel(to: "America/Los_Angeles")
        expectEqual(world.day(monday, of: board), ["Review 09:00-10:00", "Standup 11:00-12:00", "Retro 13:00-14:00 cancelled", "Handover 20:00-21:30"])
        let was = board.editor.calendar!.meetings(on: monday).map { $0.props.was?.text }
        expectEqual(was, ["2026-12-28 08:00-09:00", nil, nil, nil])
        expectEqual(span(board).zone, "America/Los_Angeles")
        let file = board.file
        world.wake(at: world.clock.now + 60)
        expectEqual(board.file, file, "written the once")
    },
    test("a record is still one further west, where its last day isn't over yet") {
        let world = try CalendarWorld([standup(), review()], now: Week.at(monday, "23:58"))
        let board = world.open(world.file())
        for _ in 0..<4 { world.pass(60) }
        world.settle()
        expect(!board.editor.calendar!.isFollowing)
        let record = board.file
        world.source.events = []
        world.travel(to: "America/Los_Angeles")
        expect(!board.editor.calendar!.isFollowing)
        expectEqual(board.file, record)
        expectEqual(world.open(record).file, record)
    },
    test("one in no time zone is at its hour wherever the Mac is, and hasn't moved") {
        var gym = standup("09:00-10:00")
        gym.isFloating = true
        let world = try CalendarWorld([gym])
        let board = world.open(world.file()), file = board.file
        (gym.start, gym.end) = (gym.start + 3 * 3600, gym.end + 3 * 3600)
        world.source.events = [gym]
        world.travel(to: "America/Los_Angeles")
        expectEqual(world.day(monday, of: board), ["Standup 09:00-10:00"])
        expectEqual(board.file, file)
    },
    test("one that takes the whole day now says on a trip when it was by the clock of there, and put back at its time hasn't moved") {
        let world = try CalendarWorld([review("14:00-15:00")])
        let board = world.open(world.file())
        var day = review("14:00-15:00")
        (day.start, day.end, day.isAllDay) = (monday.start(in: Week.zone), (monday + 1).start(in: Week.zone), true)
        world.change([day])
        @MainActor func was() -> MeetingTime? { board.editor.calendar!.meetings(on: monday).first?.props.was }
        expectEqual(was()?.text, "2026-12-28 14:00-15:00")
        (day.start, day.end) = (day.start + 3 * 3600, day.end + 3 * 3600)
        world.source.events = [day]
        world.travel(to: "America/Los_Angeles")
        expectEqual(world.day(monday, of: board), ["Review all day"])
        expectEqual(was()?.text, "2026-12-28 11:00-12:00")
        world.change([review("14:00-15:00")])
        expectEqual(world.day(monday, of: board), ["Review 11:00-12:00"])
        expectEqual(was(), nil)
    },
    test("a locked card left behind on a trip is at the hours of here once it's unlocked, and hasn't moved") {
        let world = try CalendarWorld([standup("14:00-15:00"), review("11:00-12:00")])
        let board = world.open(world.file()), id = world.meeting("review")
        world.put(on: id, of: board)
        world.change([standup("14:00-15:00")])
        board.editor.freeze([id])
        world.travel(to: "America/Los_Angeles")
        expectEqual(Set(world.day(monday, of: board)), ["Standup 11:00-12:00", "Review 11:00-12:00 cancelled"])
        board.editor.freeze([id], false)
        world.settleWithin()
        expectEqual(world.day(monday, of: board), ["Review 08:00-09:00 cancelled", "Standup 11:00-12:00"])
        expectEqual(board.editor.calendar!.meetings(on: monday).map { $0.props.was }, [nil, nil])
    },
    test("a copy of a meeting's card, wherever it's put, takes no hour of the day") {
        let world = try CalendarWorld([standup("14:00-15:00")])
        let board = world.open(world.file())
        var copy = try require(board.file.record(world.meeting("standup"))?.typed(as: MeetingCard.self)).props
        copy.frame.origin.x = 2000
        board.editor.transact("Paste") { $0.insert(ShapeRecord(copy)) }
        let slot = Slot("14:00-15:00")!, plan = ShapeID()
        let place = try require(board.editor.calendar!.hours(on: .root)).places(of: [.init(id: plan, slot: slot, x: 0)])[plan]!
        expect(place.x < DayLayout.origin.x + HourScale.lane + 20, "beside the meeting: \(place)")
        world.put(on: world.meeting("standup"), of: board)
        world.change([])
        let cancelled = try require(board.editor.calendar!.hours(on: .root)).places(of: [.init(id: plan, slot: slot, x: 0)])[plan]!
        expectEqual(cancelled, place, "one that's off the calendar and where it was takes its hour still")
    },
])
