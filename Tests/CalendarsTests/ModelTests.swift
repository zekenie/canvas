import Calendars
import Canvas
import CoreGraphics
import Foundation
import Scheduling
import TestKit

@MainActor let civilDayTests = Suite("Days", [
    test("A day counts as the calendar does, over leap years and centuries") {
        expectEqual(CivilDay("1970-01-01")?.ordinal, 0)
        expectEqual(CivilDay("2026-12-28")?.weekday, 0)
        for text in ["2024-02-29", "2000-02-29", "1999-12-31", "2027-01-01", "1900-03-01", "0001-01-01", "9999-12-31"] { expectEqual(CivilDay(text)?.text, text) }
        for wrong in ["2026-02-29", "1900-02-29", "2026-13-01", "2026-00-10", "2026-04-31", "26-04-30", "2026-4-30", "", "2026-12-28 "] {
            expect(CivilDay(wrong) == nil, "\(wrong) is no day")
        }
        expectEqual((CivilDay("2026-12-31")! + 1).text, "2027-01-01")
        expectEqual(CivilDay("2027-01-03")!.monday, Week.monday)
    },
    test("Every day over eight centuries reads back as itself, a day after the last") {
        var day = CivilDay("1600-01-01")!, wrong = 0
        for _ in 0..<292_194 {
            let (year, month, date) = day.parts
            if CivilDay(year: year, month: month, day: date) != day { wrong += 1 }
            day = day + 1
        }
        expectEqual(wrong, 0)
        expectEqual(day.text, "2400-01-01")
    },
    test("A day begins at its midnight in the zone, the day the clocks change too") {
        let spring = CivilDay("2026-03-08")!
        expectEqual((spring + 1).start(in: Week.zone).timeIntervalSince(spring.start(in: Week.zone)), 23 * 3600)
        expectEqual(CivilDay(of: spring.start(in: Week.zone), in: Week.zone), spring)
        expectEqual(CivilDay(of: spring.start(in: Week.zone).addingTimeInterval(-1), in: Week.zone), spring - 1)
    },
])

private func round<Value: Codable & Equatable>(_ value: Value) throws -> Value { try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(value)) }

@MainActor let wordTests = Suite("How days are said", [
    test("Days are said the same everywhere, times by the Mac's clock") {
        var twelve = Week.zone, twentyFour = Week.zone
        twelve.locale = Locale(identifier: "en_US")
        twentyFour.locale = Locale(identifier: "en_GB")
        expectEqual(DayWords.day(Week.monday), "Mon 28 Dec")
        expectEqual([0, 9, 12, 17, 24].map { DayWords.hour($0, in: twelve) }, ["12 AM", "9 AM", "12 PM", "5 PM", "12 AM"])
        expectEqual([0, 9, 17].map { DayWords.hour($0, in: twentyFour) }, ["00:00", "09:00", "17:00"])
        expectEqual(DayWords.when(MeetingTime("2026-12-28 14:00-15:05")!, in: twelve), "Mon 28 Dec, 2:00 – 3:05")
        expectEqual(DayWords.when(MeetingTime("2026-12-28 14:00-15:05")!, in: twentyFour), "Mon 28 Dec, 14:00 – 15:05")
        expectEqual(DayWords.times(MeetingTime("2026-12-28")!, in: twelve), "All day")
    },
    test("A file is called what it is of") {
        expectEqual(CalendarSpan(first: Week.monday, count: 1).name, "Mon 28 Dec 2026")
        expectEqual(CalendarSpan(first: Week.monday, count: 7).name, "Week of 28 Dec 2026")
        expectEqual(CalendarSpan(first: Week.monday, count: 14).name, "Sprint 28 Dec – 10 Jan 2027")
        expectEqual(CalendarSpan(first: Week.monday + 1, count: 7).name, "Sprint 29 Dec – 4 Jan 2027")
    },
])

@MainActor let storedTests = Suite("What a file keeps", [
    test("A span, a time and what became of a meeting read back as they were") {
        let span = CalendarSpan(first: Week.monday, count: 7, heard: Week.at(Week.monday, "09:41"), zone: "America/New_York")
        expectEqual(try? round(span), span)
        expectEqual(try? round(CalendarSpan(first: nil, count: 0)), CalendarSpan(first: nil, count: 3))
        for text in ["2026-12-28 14:00-15:00", "2026-12-28"] { expectEqual(MeetingTime(text)?.text, text) }
        for wrong in ["2026-12-28 ", "2026-12-28 14:00", "14:00-15:00", "2026-12-28 14:00-15:00 x"] { expect(MeetingTime(wrong) == nil, "\(wrong) is no time") }
        for off in [MeetingOff.cancelled, .moved(to: Week.monday + 7)] { expectEqual(MeetingOff(off.text), off) }
        expect(MeetingOff("moved") == nil)
    },
    test("A file follows the calendar until it was read after its last day") {
        var span = CalendarSpan(first: Week.monday, count: 2)
        expect(span.isFollowing(in: Week.zone))
        span.heard = Week.at(Week.monday + 1, "23:59")
        expect(span.isFollowing(in: Week.zone))
        span.heard = (Week.monday + 2).start(in: Week.zone)
        expect(!span.isFollowing(in: Week.zone))
        expect(!CalendarSpan(first: nil, count: 0).isFollowing(in: Week.zone))
    },
    test("The calendar keeps a card by its id alone: a copy of one is nobody's but the person's") {
        let meeting = MeetingCard(name: "Webhooks design", when: MeetingTime(day: Week.monday, slot: Slot("14:00-15:00")), event: "e", made: "e")
        func keeps<P: ShapeProps>(_ props: P, _ id: ShapeID) -> Bool { CalendarID.keeps(AnyShapeRecord(ShapeRecord(id: id, props))) }
        expect(keeps(meeting, CalendarID.meeting(made: "e")))
        expect(!keeps(meeting, ShapeID()))
        var off = meeting
        off.off = .cancelled
        expect(!keeps(off, CalendarID.meeting(made: "e")))
        expect(keeps(DayCard(day: Week.monday), CalendarID.day(Week.monday)))
        expect(!keeps(DayCard(day: Week.monday), CalendarID.day(Week.monday + 1)))
        expect(!keeps(DayCard(), ShapeID()))
        expect(keeps(MeetingDetails(made: "e"), CalendarID.details(made: "e")))
        expect(CalendarID.day(Week.monday) == CalendarID.day(Week.monday) && CalendarID.meeting(made: "e") != CalendarID.details(made: "e"))
    },
])

@MainActor private func times(_ texts: String...) -> [MeetingTime] { texts.map { MeetingTime(day: Week.monday, slot: Slot($0)) } }

@MainActor let layoutTests = Suite("Where a day has things", [
    test("One after another are each the lane wide, and at one time side by side") {
        let frames = DayLayout.frames(of: times("09:00-10:00", "10:00-11:00", "10:30-11:30"))
        expectEqual(frames[0], CGRect(x: 106, y: 9 * 78 + 1, width: 340, height: 76))
        expectEqual(frames[1].width, 167)
        expectEqual(frames[2].minX, frames[1].maxX + 6)
        expectEqual(frames[2].maxX, 446)
    },
    test("What's planned goes right of every meeting at its time, longer or earlier than it or not, and has the lane where none is") {
        let frames = DayLayout.frames(of: times("14:00-14:30", "14:00-15:00", "13:30-14:15", "16:00-17:00"), planned: 3)
        let third = (HourScale.lane - 2 * HourScale.gap) / 3
        expectEqual(frames.map(\.width), [third, third, third, HourScale.lane])
        expectEqual(frames.map(\.minX), [0, 2, 1, 0].map { DayLayout.origin.x + $0 * (third + HourScale.gap) })
    },
    test("A column is used again once it's free, and a run ends where nothing is on") {
        let frames = DayLayout.frames(of: times("09:00-12:00", "09:00-10:00", "10:00-11:00", "12:00-13:00"))
        expectEqual(frames[1].minX, frames[2].minX)
        expectEqual(frames[3].width, 340)
    },
    test("A meeting of five minutes is a line tall, and the next goes beside it") {
        let frames = DayLayout.frames(of: times("09:00-09:05", "09:05-10:00"))
        expectEqual(frames[0].height, 24)
        expect(!frames[0].intersects(frames[1]))
    },
    test("No two meetings overlap, whatever the day") {
        var seed: UInt64 = 7
        func next(_ below: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(seed >> 33) % below
        }
        var overlaps = 0, outside = 0
        for _ in 0..<300 {
            let day = (0..<next(12) + 1).map { _ in MeetingTime(day: Week.monday, slot: next(8) == 0 ? nil : Slot(start: next(1435), minutes: next(200) + 1)) }
            let frames = DayLayout.frames(of: day)
            for a in frames.indices {
                if frames[a].minX < 105.9 || frames[a].maxX > 446.1 { outside += 1 }
                for b in frames.indices where a < b && frames[a].intersects(frames[b]) { overlaps += 1 }
            }
        }
        expectEqual(overlaps, 0)
        expectEqual(outside, 0)
    },
    test("The hours are 8 to 6, and as far as anything reaches") {
        expectEqual(DayLayout.hours(of: []), 8...18)
        expectEqual(DayLayout.hours(of: [Slot("06:30-07:00")!, Slot("21:00-21:05")!]), 6...22)
        expectEqual(DayLayout.hours(of: [Slot("23:00-24:00")!]), 8...24)
    },
    test("A meeting that takes all day is a bar over the first hour") {
        let frames = DayLayout.frames(of: [MeetingTime(day: Week.monday, slot: nil), MeetingTime(day: Week.monday, slot: nil)] + times("07:00-08:00"))
        expectEqual(frames[1].maxY, 7 * 78 - 14)
        expectEqual(frames[0].maxY, frames[1].minY - 6)
    },
    test("A week is five days and the weekend, a row to each, whatever day the file starts") {
        let span = CalendarSpan(first: Week.monday + 2, count: 14)
        let frames = span.days.map { WeekLayout.frame(of: $0, in: span) }
        expectEqual(frames[0].origin, CGPoint(x: 384, y: 0))
        expectEqual(frames[3].minX, frames[4].minX)
        expectEqual(frames[4].maxY, frames[0].maxY)
        expectEqual(frames[5].origin, CGPoint(x: 0, y: 394))
        for a in frames.indices { for b in frames.indices where a < b { expect(!frames[a].intersects(frames[b]), "\(a) and \(b)") } }
    },
])

@MainActor private func pieces(_ event: CalendarEvent) -> [String] { EventPiece.pieces(of: event, in: Week.zone).map { "\($0.key) \($0.when)" } }

@MainActor let pieceTests = Suite("An event's days", [
    test("A meeting is on its day, to midnight at most") {
        expectEqual(pieces(Week.event("Standup", Week.monday, "09:30-09:45")), ["standup 2026-12-28 09:30-09:45"])
        var late = Week.event("Deploy", Week.monday, "23:00-24:00")
        late.end = late.start.addingTimeInterval(3 * 3600)
        expectEqual(pieces(late), ["deploy 2026-12-28 23:00-24:00"])
    },
    test("One with no length is still there") {
        var reminder = Week.event("Freeze", Week.monday, "17:00-18:00")
        reminder.end = reminder.start
        expectEqual(pieces(reminder), ["freeze 2026-12-28 17:00-17:01"])
    },
    test("An event over several days has one each, told apart") {
        var trip = Week.event("On call", Week.monday, nil)
        trip.end = (Week.monday + 3).start(in: Week.zone)
        expectEqual(pieces(trip), ["on call 2026-12-28", "on call#1 2026-12-29", "on call#2 2026-12-30"])
        var offsite = Week.event("Offsite", Week.monday, "15:00-16:00")
        offsite.end = Week.at(Week.monday + 1, "16:00")
        expectEqual(pieces(offsite), ["offsite 2026-12-28", "offsite#1 2026-12-29"])
    },
])
