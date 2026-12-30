import Foundation

/// What an event says of a block, and nothing else of it is ever written: which calendar it's in, what it's called and when it is.
public struct EventWords: Hashable, Sendable {
    /// `CalendarName.id`.
    public var calendar: String
    public var title: String
    public var start: Date
    public var end: Date

    public init(calendar: String, title: String, start: Date, end: Date) {
        (self.calendar, self.title, self.start, self.end) = (calendar, title, start, end)
    }

    /// To the second, as a file keeps it.
    public init(_ event: CalendarEvent) {
        func whole(_ moment: Date) -> Date { Date(timeIntervalSince1970: moment.timeIntervalSince1970.rounded(.down)) }
        self.init(calendar: event.calendar.id, title: event.title, start: whole(event.start), end: whole(event.end))
    }
}

/// One thing written to a calendar: an event for a block, or a change to one that was made for one. `from` is what it's to say as it's
/// written, or nothing is: somebody else changed it, and the file hasn't heard.
public enum CalendarChange: Hashable, Sendable {
    case make(EventWords)
    case change(EventKey, from: EventWords, to: EventWords)
    case remove(EventKey, from: EventWords)
}

public enum CalendarAnswer: Equatable, Sendable {
    /// It's on the calendar, under this key; or off it.
    case done(EventKey?)
    /// The event isn't as it was said to be, or has guests, and nothing was written.
    case stale
    /// The calendar wouldn't.
    case refused
}

extension CalendarEvent {
    /// Whether somebody else is in it, who hears of it as it's moved or called off.
    public var hasGuests: Bool { !people.isEmpty }

    /// Whether it says what a change expects, and may be changed.
    func isAs(_ words: EventWords) -> Bool { !hasGuests && !isAllDay && EventWords(self) == words }
}
