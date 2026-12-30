import Foundation

extension Slot {
    /// Whether the person reads a day in halves.
    public static func isTwelveHour(_ locale: Locale) -> Bool { locale.hourCycle == .oneToTwelve || locale.hourCycle == .zeroToEleven }

    /// `2:05`, `14:05`: a minute of the day, as they write it.
    public static func clock(_ minute: Int, in locale: Locale) -> String {
        isTwelveHour(locale) ? String(format: "%d:%02d", (minute / 60 + 11) % 12 + 1, minute % 60) : clock(minute)
    }

    /// `2:00 – 3:00`.
    public func times(in locale: Locale = .autoupdatingCurrent) -> String { "\(Slot.clock(start, in: locale)) – \(Slot.clock(end, in: locale))" }

    /// A time or a stretch as typed: `14:30`, `2pm`, `14:30-15:30`, on the quarter hour and within the day; without an end it's
    /// `minutes` long. Where a day is read in halves, an hour from one to six written plainly is the afternoon's. Nil for anything else.
    public static func typed(_ text: String, lasting minutes: Int = usual, in locale: Locale = .autoupdatingCurrent) -> Slot? {
        let ends = text.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "–", with: "-")
            .split(separator: "-", omittingEmptySubsequences: false)
        let halves = isTwelveHour(locale)
        guard ends.count <= 2, let start = time(ends[0], halves: halves), start < day else { return nil }
        guard ends.count == 2 else { return starting(at: CGFloat(start), minutes: minutes) }
        guard var end = time(ends[1], halves: halves) else { return nil }
        // "11:30-1:00" ends in the afternoon.
        if halves, end <= start, end + day / 2 <= day { end += day / 2 }
        guard end > start else { return nil }
        let from = nearest(start), to = nearest(end)
        return Slot(start: min(from, day - step), end: max(to, from + step))
    }

    /// Whether a time as typed says when it ends too.
    static func saysEnd(_ text: String) -> Bool { text.contains("-") || text.contains("–") }

    private static func nearest(_ minute: Int) -> Int { (minute + step / 2) / step * step }

    /// The minute of the day of `9`, `09:30`, `2:15pm`.
    private static func time(_ text: Substring, halves: Bool) -> Int? {
        var text = text, suffix: Substring?
        if text.hasSuffix("am") || text.hasSuffix("pm") {
            suffix = text.suffix(2)
            text = text.dropLast(2)
        }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        func number(_ part: Substring, digits: ClosedRange<Int>) -> Int? {
            digits.contains(part.utf8.count) && part.utf8.allSatisfy { (48...57).contains($0) } ? Int(part) : nil
        }
        guard parts.count <= 2, var hour = number(parts[0], digits: 1...2) else { return nil }
        let minute = parts.count == 2 ? number(parts[1], digits: 2...2) : 0
        guard let minute, minute < 60 else { return nil }
        if let suffix {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (suffix == "pm" ? 12 : 0)
        } else if halves, (1...6).contains(hour), !parts[0].hasPrefix("0") {
            hour += 12
        }
        let time = hour * 60 + minute
        return time <= day ? time : nil
    }
}
