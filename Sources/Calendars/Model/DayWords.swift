import Foundation
import Scheduling

/// How days and times are said, on cards, in panels and to VoiceOver. A day's words are the same on every Mac, as they are its board's
/// name; times are by the clock the person's Mac shows, of 12 hours or 24.
public enum DayWords {
    private static let weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// `Mon 28 Dec`: a day's name.
    public static func day(_ day: CivilDay) -> String { "\(weekdays[day.weekday]) \(date(day))" }
    /// `28 Dec`.
    public static func date(_ day: CivilDay) -> String { "\(day.parts.day) \(months[day.parts.month - 1])" }

    private static func locale(of calendar: Calendar) -> Locale { calendar.locale ?? .autoupdatingCurrent }
    public static func isTwelveHour(_ calendar: Calendar) -> Bool { Slot.isTwelveHour(locale(of: calendar)) }

    /// `9 AM`, `09:00`: an hour's label.
    public static func hour(_ hour: Int, in calendar: Calendar) -> String {
        guard isTwelveHour(calendar) else { return String(format: "%02d:00", hour) }
        return "\((hour + 11) % 12 + 1) \(hour % 24 < 12 ? "AM" : "PM")"
    }
    /// `2:05`, `14:05`: a minute of the day.
    public static func clock(_ minute: Int, in calendar: Calendar) -> String { Slot.clock(minute, in: locale(of: calendar)) }
    /// `2:00 – 3:00`.
    public static func times(_ slot: Slot, in calendar: Calendar) -> String { slot.times(in: locale(of: calendar)) }
    /// `2:00 – 3:00`, or `All day`.
    public static func times(_ when: MeetingTime, in calendar: Calendar) -> String { when.slot.map { times($0, in: calendar) } ?? "All day" }
    /// `Mon 28 Dec, 2:00 – 3:00`; `Mon 28 Dec` for all of it.
    public static func when(_ when: MeetingTime, in calendar: Calendar) -> String { when.slot.map { "\(day(when.day)), \(times($0, in: calendar))" } ?? day(when.day) }
}

extension CalendarSpan {
    /// What a file of it is called until its person calls it something: `Mon 28 Dec 2026`, `Week of 28 Dec 2026`, `Sprint 28 Dec – 10 Jan 2027`.
    public var name: String {
        guard let first, let last else { return "" }
        if count == 1 { return "\(DayWords.day(first)) \(first.parts.year)" }
        if count == 7, first.weekday == 0 { return "Week of \(DayWords.date(first)) \(first.parts.year)" }
        return "Sprint \(DayWords.date(first)) – \(DayWords.date(last)) \(last.parts.year)"
    }
}
