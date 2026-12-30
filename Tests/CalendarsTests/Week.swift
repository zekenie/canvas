import Calendars
import Canvas
import Foundation
import Scheduling

/// A made-up engineer's week, in one time zone whatever the Mac's: 28 December 2026 is its Monday.
@MainActor
enum Week {
    static let zone: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()
    static let monday = CivilDay("2026-12-28")!
    static let work = CalendarName(id: "w", title: "Work", color: "#1BADF8")
    static let home = CalendarName(id: "h", title: "Home", color: "#63DA38")

    static func at(_ day: CivilDay, _ clock: String) -> Date {
        let slot = Slot("\(clock)-24:00")!
        return zone.date(bySettingHour: slot.start / 60, minute: slot.start % 60, second: 0, of: day.start(in: zone))!
    }

    static func event(_ name: String, _ day: CivilDay, _ times: String?, key: String? = nil, calendar: CalendarName = work) -> CalendarEvent {
        let key = EventKey(key ?? name.lowercased())
        guard let times, let slot = Slot(times) else {
            return CalendarEvent(key: key, calendar: calendar, title: name, start: day.start(in: zone), end: (day + 1).start(in: zone), isAllDay: true)
        }
        let start = at(day, String(times.prefix(5)))
        return CalendarEvent(key: key, calendar: calendar, title: name, start: start, end: start.addingTimeInterval(Double(slot.minutes) * 60))
    }

    /// An event as a calendar lists one: its title, its calendar, the day from the Monday and its hours.
    static func listing(_ event: CalendarEvent) -> String {
        let day = CivilDay(of: event.start, in: zone), start = zone.dateComponents([.hour, .minute], from: event.start)
        let minute = start.hour! * 60 + start.minute!, slot = Slot(start: minute, end: minute + Int(event.end.timeIntervalSince(event.start)) / 60)
        return "\(event.title) \(event.calendar.title) \(day - monday) \(event.isAllDay ? "all day" : slot.text)"
    }

    static func reading(_ events: [CalendarEvent], calendars: [CalendarName] = [work, home], hidden: Set<String> = []) -> CalendarReading {
        CalendarReading(calendars: calendars, hidden: hidden, events: events, moment: at(monday, "08:00"))
    }
}
