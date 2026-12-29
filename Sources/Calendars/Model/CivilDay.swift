import Canvas
import CanvasRPC
import Foundation
import Scheduling

/// A day as a calendar on a wall has it: a year, a month and a day, in no time zone. Stored and written as `2026-12-28`.
public struct CivilDay: Hashable, Comparable, Sendable {
    /// Days since 1 January 1970.
    public let ordinal: Int

    public init(ordinal: Int) { self.ordinal = ordinal }

    /// Nil for a day no month has.
    public init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        // Howard Hinnant's days_from_civil: years begin in March, so a leap day is a year's last.
        let y = month <= 2 ? year - 1 : year, era = y / 400, yoe = y - era * 400
        let doy = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        ordinal = era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
        guard parts == (year, month, day) else { return nil }
    }

    /// Nil where `text` isn't one, `2026-12-28`.
    public init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.map(\.utf8.count) == [4, 2, 2], parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        self.init(year: Int(parts[0])!, month: Int(parts[1])!, day: Int(parts[2])!)
    }

    /// The day a moment is on, by `calendar`'s time zone.
    public init(of moment: Date, in calendar: Calendar) {
        let parts = CivilDay.gregorian(calendar).dateComponents([.year, .month, .day], from: moment)
        self = CivilDay(year: parts.year!, month: parts.month!, day: parts.day!) ?? CivilDay(ordinal: 0)
    }

    public var parts: (year: Int, month: Int, day: Int) {
        let z = ordinal + 719_468, era = (z >= 0 ? z : z - 146_096) / 146_097, doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365, doy = doe - (365 * yoe + yoe / 4 - yoe / 100), mp = (5 * doy + 2) / 153
        let month = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (month <= 2 ? 1 : 0), month, doy - (153 * mp + 2) / 5 + 1)
    }

    /// 0 for a Monday, to 6 for a Sunday.
    public var weekday: Int { ((ordinal + 3) % 7 + 7) % 7 }
    public var isWeekend: Bool { weekday >= 5 }
    /// The Monday of its week.
    public var monday: CivilDay { self - weekday }

    /// When it begins, by `calendar`'s time zone.
    public func start(in calendar: Calendar) -> Date {
        let (year, month, day) = parts
        let gregorian = CivilDay.gregorian(calendar)
        return gregorian.startOfDay(for: gregorian.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!)
    }

    public var text: String {
        let (year, month, day) = parts
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func + (day: CivilDay, days: Int) -> CivilDay { CivilDay(ordinal: day.ordinal + days) }
    public static func - (day: CivilDay, days: Int) -> CivilDay { CivilDay(ordinal: day.ordinal - days) }
    public static func - (a: CivilDay, b: CivilDay) -> Int { a.ordinal - b.ordinal }
    public static func < (a: CivilDay, b: CivilDay) -> Bool { a.ordinal < b.ordinal }

    static let pattern = "[0-9]{4}-[0-1][0-9]-[0-3][0-9]"

    /// The calendar days are counted by, whichever the person's Mac shows dates in, in its time zone.
    static func gregorian(_ calendar: Calendar) -> Calendar {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian
    }
}

extension CivilDay: Codable, SchemaDescribed, CustomStringConvertible {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let day = CivilDay(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "isn't a day (2026-12-28)")
        }
        self = day
    }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
    public static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "string", "pattern": .string("^\(pattern)$"), "examples": ["2026-12-28"]]
    }
    public var description: String { text }
}

/// When a meeting is, on one day of a board: the day, and the time, none for one that takes all of it. Stored and written as
/// `2026-12-28 14:00-15:00`, or `2026-12-28`.
public struct MeetingTime: Hashable, Sendable {
    public var day: CivilDay
    public var slot: Slot?

    public init(day: CivilDay, slot: Slot?) {
        self.day = day
        self.slot = slot
    }

    public init?(_ text: String) {
        let parts = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard parts.count <= 2, let day = CivilDay(parts[0]) else { return nil }
        self.init(day: day, slot: nil)
        guard parts.count == 2 else { return }
        guard let slot = Slot(parts[1]) else { return nil }
        self.slot = slot
    }

    public var isAllDay: Bool { slot == nil }

    /// This time, written by `old`'s time zone, as `calendar`'s has the same moments; a day taken whole is that day in both.
    func carried(from old: Calendar, to calendar: Calendar) -> MeetingTime {
        guard let slot, old.timeZone != calendar.timeZone else { return self }
        let (year, month, number) = day.parts, gregorian = CivilDay.gregorian(old)
        func moment(_ minute: Int) -> Date { gregorian.date(from: DateComponents(year: year, month: month, day: number, hour: minute / 60, minute: minute % 60))! }
        return EventPiece.time(from: moment(slot.start), to: moment(slot.end), in: calendar)
    }

    public var text: String { slot.map { "\(day.text) \($0.text)" } ?? day.text }
}

extension MeetingTime: Codable, SchemaDescribed, CustomStringConvertible {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let time = MeetingTime(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "isn't a meeting's time (2026-12-28 14:00-15:00)")
        }
        self = time
    }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
    public static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "string", "pattern": .string("^\(CivilDay.pattern)( \(Slot.pattern))?$"), "examples": ["2026-12-28 14:00-15:00", "2026-12-28"]]
    }
    public var description: String { text }
}

extension Calendar {
    /// It in the time zone called `identifier`; as it is for none, or for one this Mac doesn't know.
    func inZone(_ identifier: String?) -> Calendar {
        guard let zone = identifier.flatMap(TimeZone.init(identifier:)) else { return self }
        var there = self
        there.timeZone = zone
        return there
    }
}
