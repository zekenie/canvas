import Calendars
import CoreGraphics
import Foundation
import TestKit
import os

private let work = CalendarName(id: "w", title: "Work", color: "#1BADF8")

@MainActor private func facts(_ change: (inout EventFacts) -> Void = { _ in }) -> EventFacts {
    var facts = EventFacts(serverID: "abc@acme", itemID: "local-1", calendar: work, title: " Webhooks design ", start: Week.at(Week.monday, "14:00"), end: Week.at(Week.monday, "15:00"))
    change(&facts)
    return facts
}

@MainActor let factsTests = Suite("What the Mac's calendar says of an event", [
    test("a cancelled event is left out, and one the person declined; one somebody else declined isn't") {
        expectEqual(facts().event(in: Week.zone)?.title, "Webhooks design")
        expect(facts { $0.isCancelled = true }.event(in: Week.zone) == nil)
        expect(facts { $0.attendees = [.init(name: "Dana", status: .declined, isMe: true)] }.event(in: Week.zone) == nil)
        expect(facts { $0.attendees = [.init(name: "Sam", status: .declined), .init(name: "Dana", status: .accepted, isMe: true)] }.event(in: Week.zone) != nil)
        expect(facts { $0.start = nil }.event(in: Week.zone) == nil)
    },
    test("an event is known by its name on its server, else the Mac's, and one of a series by when the series has it, wherever it was moved") {
        expectEqual(facts().key, EventKey("abc@acme"))
        expectEqual(facts { $0.serverID = nil }.key, EventKey("local-1"))
        expectEqual(facts { $0.serverID = "" }.key, EventKey("local-1"))
        let usual = Week.at(Week.monday, "14:00")
        let one = facts { $0.repeats = true; $0.occurrence = usual }
        expectEqual(one.key, EventKey(event: "abc@acme", occurrence: usual))
        let moved = facts { $0.isDetached = true; $0.occurrence = usual; $0.start = Week.at(Week.monday + 1, "09:00") }
        expectEqual(moved.key, one.key)
        expect(one.key.event == ("abc@acme", true))
        expect(EventKey("a/b").event == ("a/b", false))
        expectEqual(facts { $0.occurrence = usual }.key, EventKey("abc@acme"), "an event on its own has no other")
    },
    test("one of a series changed by itself keeps the series' key, whatever EventKit adds to its name") {
        let usual = Week.at(Week.monday, "14:00")
        let one = facts { $0.repeats = true; $0.occurrence = usual }
        let moved = facts { $0.serverID = "abc@acme/RID=788450400"; $0.isDetached = true; $0.occurrence = usual; $0.start = Week.at(Week.monday + 1, "09:00") }
        expectEqual(moved.key, one.key)
        expectEqual(facts { $0.serverID = "abc@acme/RID=788450400" }.key, EventKey("abc@acme/RID=788450400"), "one that's of no series is called what it's called")
        expectEqual(facts { $0.serverID = "a/RID=b"; $0.repeats = true; $0.occurrence = usual }.key, EventKey(event: "a/RID=b", occurrence: usual))
    },
    test("a day off that repeats is the same one on a Mac that has travelled") {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        @MainActor func off(_ calendar: Calendar) -> EventKey {
            let start = Week.monday.start(in: calendar)
            return facts { $0.isAllDay = true; $0.isFloating = true; $0.repeats = true; $0.start = start; $0.occurrence = start }.key(in: calendar)
        }
        expectEqual(off(Week.zone), off(tokyo))
    },
    test("people: whoever called it first, everybody by name, rooms left out, an address where there's no name") {
        let priya = URL(string: "mailto:priya@acme.example")!
        let event = facts {
            $0.organizer = .init(name: "Priya Nair", address: priya)
            $0.attendees = [.init(name: "Dana Reyes", address: URL(string: "mailto:dana@acme.example"), status: .accepted, isMe: true),
                            .init(name: "Priya Nair", address: priya, status: .accepted),
                            .init(name: "Room 4", isThing: true, status: .accepted),
                            .init(address: URL(string: "mailto:sam%2Bcal@acme.example"), status: .tentative), .init(name: "Lee", status: .pending)]
        }.event(in: Week.zone)
        expectEqual(event?.people, [
            EventPerson(name: "Priya Nair", answer: .going, isOrganizer: true), EventPerson(name: "Dana Reyes", answer: .going),
            EventPerson(name: "sam+cal@acme.example", answer: .maybe), EventPerson(name: "Lee", answer: .waiting),
        ])
        let absent = facts { $0.organizer = .init(name: "Priya Nair", address: priya); $0.attendees = [.init(name: "Lee", status: .declined)] }
        expectEqual(absent.people.map(\.name), ["Priya Nair", "Lee"])
        expectEqual(facts { $0.organizer = .init(name: "Dana", isMe: true) }.people, [], "nobody else is in one's own")
    },
    test("the link is the event's own page, else where its call is joined, and never anything but a web page") {
        func link(_ url: String? = nil, place: String? = nil, notes: String? = nil) -> String? {
            EventLink.of(url.flatMap { URL(string: $0) }, place: place, notes: notes)?.absoluteString
        }
        expectEqual(link("https://acme.example/agenda", notes: "https://acme.zoom.us/j/1"), "https://acme.example/agenda")
        expectEqual(link("file:///etc/passwd"), nil)
        expectEqual(link("x-apple.systempreferences:a", place: "https://meet.google.com/abc-defg-hij"), "https://meet.google.com/abc-defg-hij")
        expectEqual(link(notes: "Agenda: https://acme.example/doc\nJoin <a href=\"https://acme.zoom.us/j/99?pwd=a&amp;b=c\">here</a>."), "https://acme.zoom.us/j/99?pwd=a&b=c")
        expectEqual(link(notes: "(https://teams.microsoft.com/l/meetup-join/19%3a/0?context=x)."), "https://teams.microsoft.com/l/meetup-join/19%3a/0?context=x")
        expectEqual(link(notes: "https://zoom.us/zoomconference and https://zoom.us.evil.example/j/1 and http://zoom.us/j/1"), nil)
    },
    test("what Google Calendar keeps in the notes for a call isn't notes: the block goes, the link in it is the event's, and what somebody wrote stays") {
        let rule = "-::~:~::~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~::~:~::-"
        let block = """
            \(rule)
            Join with Google Meet: https://meet.google.com/abc-defg-hij

            Learn more about Meet at: https://support.google.com/a/users/answer/9282720

            Please do not edit this section.
            \(rule)
            """
        @MainActor func notes(_ text: String) -> String? { facts { $0.notes = text }.event(in: Week.zone)?.notes }
        let bare = facts { $0.notes = block }.event(in: Week.zone)
        expect(bare != nil && bare?.notes == nil, "\(bare?.notes ?? "-")")
        expectEqual(bare?.link?.absoluteString, "https://meet.google.com/abc-defg-hij")
        expectEqual(notes("Bring the numbers.\n\n" + block), "Bring the numbers.")
        expectEqual(notes("Before.\r\n" + block + "\r\nAfter.\n\n" + block), "Before.\n\nAfter.")
        expectEqual(notes("Before.\n" + rule + "\nAfter, its end cut off."), "Before.\n\nAfter, its end cut off.", "nothing anybody wrote goes with a rule alone")
        expectEqual(notes("a -:: b ::- c\n-----"), "a -:: b ::- c\n-----")
        expectEqual(notes("  \n "), nil)
    },
    test("a color comes as sRGB, whatever it's in") {
        expectEqual(ColorText.of(CGColor(srgbRed: 27 / 255, green: 173 / 255, blue: 248 / 255, alpha: 1)), "#1BADF8")
        expectEqual(ColorText.of(CGColor(gray: 1, alpha: 1)), "#FFFFFF")
        expectEqual(ColorText.of(nil), "#8E8E93")
    },
    test("a long stretch is asked for in pieces under four years, with nothing left out between them") {
        let from = Week.at(Week.monday, "00:00"), to = from.addingTimeInterval(10 * 366 * 24 * 3600)
        let pieces = Stretch.pieces(from: from, to: to)
        expectEqual(pieces.first?.from, from)
        expectEqual(pieces.last?.to, to)
        expect(zip(pieces, pieces.dropFirst()).allSatisfy { $0.to == $1.from })
        expect(pieces.allSatisfy { $0.to.timeIntervalSince($0.from) < 4 * 365 * 24 * 3600 })
        expectEqual(Stretch.pieces(from: from, to: from).count, 0)
    },
])

@MainActor private func file(_ text: String) throws -> (url: URL, calendar: CalendarFile) {
    let folder = FileManager.default.temporaryDirectory.appending(path: "calendar-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    afterThisTest { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appending(path: "calendar.json")
    try Data(text.utf8).write(to: url)
    let now = Week.at(Week.monday + 2, "09:00"), zone = Week.zone
    return (url, CalendarFile(url, clock: { now }, zone: { zone }))
}

@MainActor private func read(_ calendar: CalendarFile, days: Int = 14) throws -> CalendarReading? {
    let from = Week.monday.start(in: Week.zone), to = (Week.monday + days).start(in: Week.zone)
    return try awaitResult { await calendar.reading(from: from, to: to, also: [], hiding: []) }
}

@MainActor let pretendFileTests = Suite("A pretend calendar in a file", [
    test("its days count from the one it says, its series are an event a day, and what's cancelled is left out") {
        let (_, calendar) = try file("""
            { "from": "monday", "calendars": [{ "title": "Work" }, { "title": "Home", "color": "#63DA38" }],
              "events": [
                { "title": "Standup", "day": [0, 1], "time": "09:30-09:45" },
                { "title": "On call", "day": 1, "days": 3 },
                { "title": "Deploy", "day": 0, "time": "23:30-00:30", "calendar": "Home" },
                { "title": "Design", "day": 2, "time": "14:00-15:00", "organizer": "Priya Nair", "people": ["Dana Reyes", "Sam Okafor: maybe"], "place": "https://meet.google.com/abc-defg-hij" },
                { "title": "Offsite", "day": 2, "cancelled": true }] }
            """)
        let events = try require(try read(calendar)).events
        expectEqual(events.map(\.key.text), ["standup/0", "standup/1", "on call", "deploy", "design"])
        expectEqual(events[1].start, Week.at(Week.monday + 1, "09:30"))
        expectEqual(events[2].end, (Week.monday + 4).start(in: Week.zone))
        expectEqual(events[3].end, Week.at(Week.monday + 1, "00:30"))
        expectEqual(events[3].calendar.color, "#63DA38")
        expectEqual(events[4].people.map(\.name), ["Priya Nair", "Dana Reyes", "Sam Okafor"])
        expectEqual(events[4].people.map(\.answer), [.going, .going, .maybe])
        expectEqual(events[4].link?.host, "meet.google.com")
    },
    test("one with a mistake in it says which, and reads as nothing") {
        for (text, trouble) in [(#"{ "from": "someday", "calendars": [], "events": [] }"#, CalendarFile.Trouble.day("someday")),
                                (#"{ "calendars": [{ "title": "Work" }], "events": [{ "title": "A", "day": 0, "time": "9-10" }] }"#, .time("9-10")),
                                (#"{ "calendars": [{ "title": "Work" }], "events": [{ "title": "A", "day": 0, "calendar": "Play" }] }"#, .calendar("Play"))] {
            expectThrows(trouble) {
                _ = try CalendarFile.events(of: JSONDecoder().decode(CalendarFile.Contents.self, from: Data(text.utf8)), now: Week.at(Week.monday, "09:00"), in: Week.zone)
            }
        }
    },
    test("it can say the person hasn't been asked, and what they answer") {
        let (_, calendar) = try file(#"{ "access": "notAsked", "answer": "refused", "calendars": [], "events": [] }"#)
        expectEqual(try awaitResult { await calendar.access() }, .notAsked)
        expectEqual(try awaitResult { await calendar.askForAccess() }, .refused)
        expectEqual(try awaitResult { await calendar.access() }, .refused)
        expect(try read(calendar) == nil)
    },
    test("it tells of the file written over and of another put in its place") {
        let (url, calendar) = try file(#"{ "calendars": [], "events": [] }"#)
        let heard = OSAllocatedUnfairLock(initialState: 0)
        let changes = calendar.changes
        let listening = Task { for await _ in changes { heard.withLock { $0 += 1 } } }
        defer { listening.cancel() }
        for isAtomic in [true, false, true] {
            // What the write before said, all of it.
            for _ in 0..<20 { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002)) }
            let before = heard.withLock { $0 }
            try Data(#"{ "calendars": [{ "title": "Work" }], "events": [] }"#.utf8).write(to: url, options: isAtomic ? .atomic : [])
            spinRunLoop(until: { heard.withLock { $0 } > before })
        }
    },
    test("with CANVAS_CALENDAR set the hub reads that file and the Mac's calendar isn't touched") {
        let (url, _) = try file(#"{ "calendars": [], "events": [] }"#)
        expect(CalendarHub.standard(environment: [CalendarFile.key: url.path]).source is CalendarFile)
        // Made, and asked nothing: a store of the Mac's is made as it's first asked something.
        expect(CalendarHub.standard(environment: [:]).source is EventKitCalendar)
    },
])
