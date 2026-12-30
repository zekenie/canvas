import Calendars
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import TestKit
import os

@MainActor private let standup = Week.event("Standup", Week.monday, "09:30-09:45")

/// While shut, a reading that was begun doesn't land, nor the answer to what was written.
final class Gate: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)
    var isShut: Bool {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }
}

struct SlowCalendar: CalendarSource {
    let calendar: PretendCalendar
    let gate: Gate
    init(_ calendar: PretendCalendar, _ gate: Gate) { (self.calendar, self.gate) = (calendar, gate) }

    func access() async -> CalendarAccess { await calendar.access() }
    func askForAccess() async -> CalendarAccess { await calendar.askForAccess() }
    func reading(from: Date, to: Date, also: Set<EventKey>, hiding: Set<String>) async -> CalendarReading? {
        let reading = await calendar.reading(from: from, to: to, also: also, hiding: hiding)
        while gate.isShut { try? await Task.sleep(for: .milliseconds(1)) }
        return reading
    }
    func write(_ change: CalendarChange) async -> CalendarAnswer {
        let answer = await calendar.write(change)
        while gate.isShut { try? await Task.sleep(for: .milliseconds(1)) }
        return answer
    }
    var changes: AsyncStream<Void> { calendar.changes }
}

@MainActor let hubTests = Suite("Reading the calendar for open files", [
    test("nothing is read, and nobody is asked, until a file of some days is on screen") {
        let world = try CalendarWorld([standup], access: .notAsked)
        world.open(CanvasFile())
        let days = world.open(world.file(), seen: false)
        world.settle()
        expectEqual(world.source.given, .notAsked)
        expectEqual(world.hub.access, nil)
        world.show(days)
        expectEqual(world.hub.access, .allowed)
        expectEqual(world.source.readings, 1)
        expectEqual(world.day(Week.monday, of: days), ["Standup 09:30-09:45"])
    },
    test("the person is asked once, and one who refuses isn't asked again by another file") {
        let world = try CalendarWorld([standup], access: .notAsked)
        world.source.willAnswer = .refused
        let board = world.open(world.file())
        expectEqual(world.hub.access, .refused)
        expect(board.editor.calendar!.isRefused)
        expectEqual(world.day(Week.monday, of: board), [])
        world.open(world.file())
        expectEqual(world.source.readings, 0)
        expectEqual(world.pages, [])
        // Asking for it is System Settings' then.
        world.hub.askForAccess()
        expectEqual(world.pages, [CalendarHub.settingsPage])
    },
    test("access given in System Settings is found as the app comes forward, and taken away leaves the file as it was") {
        let world = try CalendarWorld([standup], access: .refused)
        let board = world.open(world.file())
        expectEqual(world.day(Week.monday, of: board), [])
        world.source.given = .allowed
        world.hub.activated()
        world.settle()
        expectEqual(world.day(Week.monday, of: board), ["Standup 09:30-09:45"])
        expect(board.editor.calendar!.event(of: world.meeting("standup")) != nil)
        world.source.given = .refused
        spinRunLoop(until: { world.pass(0.25); return world.hub.access == .refused })
        world.settle()
        expectEqual(world.day(Week.monday, of: board), ["Standup 09:30-09:45"])
        expect(board.editor.calendar!.event(of: world.meeting("standup")) == nil, "who is in it isn't known any more")
    },
    test("an hour goes by and the calendar isn't read again; a change on it is, once for all that came with it") {
        let world = try CalendarWorld([standup])
        let board = world.open(world.file())
        for _ in 0..<60 { world.pass(60) }
        world.settle()
        expectEqual(world.source.readings, 1)
        world.change { calendar in
            calendar.events = []
            calendar.events = [standup]
            calendar.events = [standup, Week.event("Review", Week.monday, "11:00-12:00")]
        }
        expectEqual(world.source.readings, 2)
        expectEqual(world.day(Week.monday, of: board), ["Standup 09:30-09:45", "Review 11:00-12:00"])
    },
    test("two files follow one hub: opened together they are read together, and both hear of a change") {
        let world = try CalendarWorld([standup, Week.event("Planning", Week.monday + 1, "10:00-11:00")])
        let monday = world.open(world.file(), seen: false), week = world.open(world.file(days: 5), seen: false)
        for board in [monday, week] { board.editor.setOnScreen(true) }
        expectEqual(world.source.readings, 0)
        for board in [monday, week] { board.editor.viewportDidResize(to: CGSize(width: 900, height: 700)); board.editor.setOnScreen(true) }
        world.settle()
        expect(world.source.readings <= 2, "\(world.source.readings)")
        world.change([standup])
        expectEqual(world.day(Week.monday, of: monday), ["Standup 09:30-09:45"])
        expectEqual(world.day(Week.monday, of: week), ["Standup 09:30-09:45"])
        expectEqual(world.day(Week.monday + 1, of: week), [])
    },
    test("a file's timers are its own: the hub goes on by another's when the one it waited on is closed") {
        let world = try CalendarWorld([standup])
        let first = world.open(world.file()), second = world.open(world.file())
        world.source.events = [Week.event("Standup", Week.monday, "10:30-10:45")]
        spinRunLoop(until: { first.scheduler.pendingCount > 1 })
        world.close(first)
        // The harness is this test's to let go of, so the file's hold is let go of by what it's of.
        first.editor.fromOutside { first.editor.transact { $0.setFileValue(CalendarSpanProperty.self, to: CalendarSpan(first: nil, count: 0)) } }
        for _ in 0..<8 { world.pass(0.25) }
        world.settle()
        expectEqual(world.day(Week.monday, of: second), ["Standup 10:30-10:45"])
    },
    test("with every file closed a change on the calendar is let be") {
        let world = try CalendarWorld([standup])
        autoreleasepool {
            let board = world.open(world.file())
            world.close(board)
        }
        let before = world.source.readings
        world.source.events = []
        for _ in 0..<10 { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002)) }
        world.hub.timeMoved()
        world.settle()
        expectEqual(world.source.readings, before)
    },
    test("a time zone crossed with no file open leaves nothing that was read before to go by") {
        let world = try CalendarWorld([standup])
        autoreleasepool {
            let board = world.open(world.file(days: 5))
            world.close(board)
        }
        world.travel(to: "America/Los_Angeles")
        expectEqual(world.source.readings, 1)
        let tuesday = world.open(world.file(Week.monday + 1))
        expectEqual(world.source.readings, 2)
        expectEqual(world.day(Week.monday + 1, of: tuesday), [])
    },
    test("a file whose days are over gets its last reading from the calendar as it is, not from one known to be old") {
        let world = try CalendarWorld([standup])
        let file = autoreleasepool {
            let board = world.open(world.file())
            defer { world.close(board) }
            return board.file
        }
        world.clock.now = Week.at(Week.monday + 1, "09:00")
        autoreleasepool {
            let week = world.open(world.file(days: 5))
            world.close(week)
        }
        // With no file to tell, nothing is read for it.
        world.source.events = [Week.event("Daily", Week.monday, "09:30-09:45", key: "standup")]
        for _ in 0..<10 { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002)) }
        world.clock.now = Week.at(Week.monday + 1, "10:00")
        let later = world.open(file)
        expectEqual(world.day(Week.monday, of: later), ["Daily 09:30-09:45"])
        expect(!later.editor.calendar!.isFollowing)
    },
    test("a file opened while the calendar is being read waits for that reading") {
        let gate = Gate()
        let world = try CalendarWorld([standup], wrapping: { SlowCalendar($0, gate) })
        let file = autoreleasepool {
            let board = world.open(world.file())
            defer { world.close(board) }
            return board.file
        }
        world.clock.now = Week.at(Week.monday + 1, "09:00")
        world.open(world.file(days: 5))
        let before = world.source.readings
        gate.isShut = true
        world.source.events = [Week.event("Daily", Week.monday, "09:30-09:45", key: "standup")]
        spinRunLoop(until: { world.pass(0.25); return world.source.readings > before })
        let later = world.open(file, seen: false)
        later.editor.viewportDidResize(to: CGSize(width: 900, height: 700))
        later.editor.setOnScreen(true)
        world.pass(0.1)
        expectEqual(world.day(Week.monday, of: later), ["Standup 09:30-09:45"], "not from the reading before")
        gate.isShut = false
        world.settle()
        expectEqual(world.day(Week.monday, of: later), ["Daily 09:30-09:45"])
    },
    test("a calendar left out takes its meetings with it, all but what's used, is kept in the preferences, and comes back") {
        let choices = CalendarChoices.memory
        let world = try CalendarWorld([standup, Week.event("Dentist", Week.monday, "12:00-13:00", calendar: Week.home), Week.event("School run", Week.monday, "15:00-15:30", calendar: Week.home)], choices: choices)
        let board = world.open(world.file())
        world.put(on: world.meeting("dentist"), of: board)
        world.hub.show(Week.home, false)
        world.settle()
        expectEqual(world.hub.hidden, ["h"])
        expectEqual(world.day(Week.monday, of: board), ["Standup 09:30-09:45", "Dentist 12:00-13:00"], "it isn't cancelled, only not read")
        let later = try CalendarWorld([standup, Week.event("School run", Week.monday, "15:00-15:30", calendar: Week.home)], choices: choices)
        expectEqual(later.day(Week.monday, of: later.open(later.file())), ["Standup 09:30-09:45"])
        world.hub.show(Week.home, true)
        world.settle()
        expectEqual(world.day(Week.monday, of: board), ["Standup 09:30-09:45", "Dentist 12:00-13:00", "School run 15:00-15:30"])
    },
    test("birthdays and holidays are left out until they're asked for") {
        let holidays = CalendarName(id: "us", title: "Holidays", color: "#FF0000", isSubscribed: true)
        let world = try CalendarWorld([standup, Week.event("Boxing Day (observed)", Week.monday, nil, calendar: holidays)], calendars: [Week.work, holidays])
        let board = world.open(world.file())
        expectEqual(world.day(Week.monday, of: board), ["Standup 09:30-09:45"])
        expectEqual(world.hub.hidden, ["us"])
        world.hub.show(holidays, true)
        world.settle()
        expectEqual(world.day(Week.monday, of: board).count, 2)
    },
    test("the list of calendars is read for Settings with no file open, and asks nobody") {
        let world = try CalendarWorld([standup])
        world.hub.readCalendars()
        world.settle()
        expectEqual(world.hub.calendars, [Week.work, Week.home])
        let other = try CalendarWorld(access: .notAsked)
        other.hub.readCalendars()
        other.settle()
        expectEqual(other.source.given, .notAsked)
        expectEqual(other.hub.access, .notAsked)
        other.hub.askForAccess()
        other.settle()
        expectEqual(other.hub.access, .allowed)
    },
    test("asked for before it's known that the person refused, the way to give it opens") {
        let world = try CalendarWorld(access: .refused)
        world.hub.askForAccess()
        world.settle()
        expectEqual(world.pages, [CalendarHub.settingsPage])
    },
])
