import Foundation

/// A day: no time, no zone. Counted from 1 January 1970 in the Gregorian calendar, so a day less a day is a number of days, and
/// a day and a number is a day.
public struct FormulaDay: Hashable, Comparable, Sendable {
    /// Days after 1 January 1970; negative for one before it.
    public let number: Int

    public init(number: Int) { self.number = number }

    /// The day of a year, a month and a day of the month, counted on where a month or a day is past its end (month 13 is the next
    /// year's January, day 0 the last of the month before).
    public init(year: Int, month: Int, day: Int) {
        let months = year * 12 + (month - 1)
        let y = months >= 0 ? months / 12 : -((11 - months) / 12), m = months - y * 12 + 1
        // Counted from 1 March, so a leap day is the last of its year.
        let shifted = m <= 2 ? y - 1 : y
        let era = (shifted >= 0 ? shifted : shifted - 399) / 400, yearOfEra = shifted - era * 400
        let dayOfYear = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5
        number = era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468 + (day - 1)
    }

    /// The day a moment is in, in a zone.
    public init(_ moment: Date, in zone: TimeZone) {
        number = Int(((moment.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: moment))) / 86_400).rounded(.down))
    }

    /// `2026-12-31`; nil for any other text, and for a day no calendar has (`2026-02-30`).
    public init?(iso text: String) {
        let utf8 = Array(text.utf8)
        guard utf8.count == 10, utf8[4] == UInt8(ascii: "-"), utf8[7] == UInt8(ascii: "-") else { return nil }
        func digits(_ range: Range<Int>) -> Int? {
            var value = 0
            for byte in utf8[range] {
                guard (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) else { return nil }
                value = value * 10 + Int(byte - UInt8(ascii: "0"))
            }
            return value
        }
        guard let year = digits(0..<4), let month = digits(5..<7), let day = digits(8..<10), (1...12).contains(month), day >= 1 else { return nil }
        let made = FormulaDay(year: year, month: month, day: day)
        guard made.parts == (year, month, day) else { return nil }
        self = made
    }

    /// The day a value typed on a board says: `2026-12-31`, or a date with its time (`2026-12-31T09:30:00Z`, how a field that takes
    /// one keeps even a day typed in it), which counts as the day it is written as, whatever its zone.
    public init?(typed text: String) {
        if let day = FormulaDay(iso: text) { self = day; return }
        let utf8 = text.utf8
        guard utf8.count >= 16, utf8.count <= 40 else { return nil }
        let bytes = Array(utf8), time = bytes[11...]
        guard bytes[10] | 0x20 == UInt8(ascii: "t"), bytes[13] == UInt8(ascii: ":"),
              time.allSatisfy({ $0 >= UInt8(ascii: "0") && $0 <= UInt8(ascii: ":") || "+-.Zz".utf8.contains($0) }),
              [11, 12, 14, 15].allSatisfy({ bytes[$0] <= UInt8(ascii: "9") && bytes[$0] >= UInt8(ascii: "0") }),
              let day = FormulaDay(iso: String(text.prefix(10))) else { return nil }
        self = day
    }

    /// As the calendar writes it.
    public var parts: (year: Int, month: Int, day: Int) {
        let shifted = number + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097, dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let month = (5 * dayOfYear + 2) / 153
        let m = month < 10 ? month + 3 : month - 9
        return (yearOfEra + era * 400 + (m <= 2 ? 1 : 0), m, dayOfYear - (153 * month + 2) / 5 + 1)
    }

    /// `2026-12-31`: as a formula, a file and the command line write it.
    public var iso: String {
        func padded(_ value: Int, _ width: Int) -> String {
            let text = String(value)
            return String(repeating: "0", count: max(0, width - text.count)) + text
        }
        let (year, month, day) = parts
        return "\(padded(year, 4))-\(padded(month, 2))-\(padded(day, 2))"
    }

    public static func < (a: FormulaDay, b: FormulaDay) -> Bool { a.number < b.number }
}
