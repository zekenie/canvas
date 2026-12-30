import Foundation
import Scheduling

// What the calendar says, as values: read from the Mac's calendars, or from a pretend one's file, and shown as it is now. Of it a board
// keeps only what `MeetingCard` does.

/// A calendar a person has: Work, Home, a shared one.
public struct CalendarName: Hashable, Sendable {
    /// The Mac's own name for it, which another Mac may not share.
    public let id: String
    public let title: String
    /// `#1BADF8`.
    public let color: String
    /// Whether it is birthdays, holidays or another the person only subscribes to, which is left out until they ask for it.
    public let isSubscribed: Bool
    /// Whether it takes events of theirs: not one they only subscribe to, or that somebody shares with them to look at.
    public let isWritable: Bool
    /// Whose it is (iCloud, Google), which tells two of one title apart; empty for a pretend one.
    public let account: String

    public init(id: String, title: String, color: String, isSubscribed: Bool = false, isWritable: Bool? = nil, account: String = "") {
        self.id = id
        self.title = title
        self.color = color
        self.isSubscribed = isSubscribed
        self.isWritable = isWritable ?? !isSubscribed
        self.account = account
    }
}

/// Which event it is, from one reading to the next: the event's own name on its server, and, for one of a series, which of them.
public struct EventKey: Hashable, Sendable {
    public let text: String
    public init(_ text: String) { self.text = text }
    /// `occurrence`: when this one of a series is by the series, whenever it was moved to; nil for an event that isn't of one.
    public init(event: String, occurrence: Date?) {
        text = occurrence.map { "\(event)/\($0.formatted(.iso8601))" } ?? event
    }

    /// The event's own name, and whether the key is of one of a series.
    public var event: (name: String, isOccurrence: Bool) {
        guard let slash = text.lastIndex(of: "/"), (try? Date(String(text[text.index(after: slash)...]), strategy: .iso8601)) != nil else { return (text, false) }
        return (String(text[..<slash]), true)
    }
}

public struct EventPerson: Hashable, Sendable {
    public enum Answer: String, Codable, Sendable { case going, maybe, declined, waiting }
    public let name: String
    public let answer: Answer
    public let isOrganizer: Bool

    public init(name: String, answer: Answer, isOrganizer: Bool = false) {
        self.name = name
        self.answer = answer
        self.isOrganizer = isOrganizer
    }
}

public struct CalendarEvent: Equatable, Sendable {
    public var key: EventKey
    public var calendar: CalendarName
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// It's in no time zone: at the same hour wherever the Mac is.
    public var isFloating: Bool
    public var place: String?
    public var notes: String?
    /// Where it is joined, or its page.
    public var link: URL?
    public var people: [EventPerson]

    public init(key: EventKey, calendar: CalendarName, title: String, start: Date, end: Date, isAllDay: Bool = false, isFloating: Bool = false, place: String? = nil,
                notes: String? = nil, link: URL? = nil, people: [EventPerson] = []) {
        self.key = key
        self.calendar = calendar
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.isFloating = isFloating
        self.place = place
        self.notes = notes
        self.link = link
        self.people = people
    }
}

/// The calendars, and the events that touch some days, all read at one moment. A cancelled event, and one the person declined, isn't
/// among them.
public struct CalendarReading: Equatable, Sendable {
    /// Every calendar there is.
    public var calendars: [CalendarName]
    /// Those left out, by id (Settings ▸ Calendar): their events aren't among these.
    public var hidden: Set<String>
    public var events: [CalendarEvent]
    public var moment: Date

    public init(calendars: [CalendarName], hidden: Set<String> = [], events: [CalendarEvent], moment: Date) {
        self.calendars = calendars
        self.hidden = hidden
        self.events = events
        self.moment = moment
    }

    /// What a calendar whose events are all known answers for a stretch of time, and for events named beside it.
    init(of all: [CalendarEvent], calendars: [CalendarName], from: Date, to: Date, also: Set<EventKey>, hiding: Set<String>) {
        self.init(calendars: calendars, hidden: hiding, events: all.filter { event in
            !hiding.contains(event.calendar.id) && (event.start < to && event.end > from || also.contains(event.key))
        }, moment: from)
    }
}

/// An event on one of its days, as a card there says it: all of an event but one over several days, which has one of these a day.
public struct EventPiece: Equatable, Sendable {
    public var event: CalendarEvent
    /// Which of the event's days it is, from 0.
    public var index: Int
    public var when: MeetingTime
    /// What the card keeps to know it by.
    public var key: String { index == 0 ? event.key.text : "\(event.key.text)#\(index)" }

    /// The keys an event may be known by, for what a card keeps (`key`): all of it, and, for a day of an event over several, the event's.
    public static func events(ofKey key: String) -> [EventKey] {
        guard let hash = key.lastIndex(of: "#"), Int(key[key.index(after: hash)...]) != nil else { return [EventKey(key)] }
        return [EventKey(key), EventKey(String(key[..<hash]))]
    }

    /// An event's days, by `calendar`'s time zone. A timed one shorter than a day is on the day it starts, to midnight at most; one that
    /// takes whole days, or more than one, is a day-long piece on each it touches.
    public static func pieces(of event: CalendarEvent, in calendar: Calendar) -> [EventPiece] {
        let first = CivilDay(of: event.start, in: calendar)
        if !event.isAllDay, event.end.timeIntervalSince(event.start) < 24 * 3600 {
            return [EventPiece(event: event, index: 0, when: time(from: event.start, to: event.end, in: calendar))]
        }
        // Its end is the midnight after its last day, or a moment in it.
        let last = max(first, CivilDay(of: event.end.addingTimeInterval(-1), in: calendar))
        return (0...min(last - first, 366)).map { EventPiece(event: event, index: $0, when: MeetingTime(day: first + $0, slot: nil)) }
    }

    /// The time zone `when` is in, or `was` where that alone is a time of day, as a card keeps it (`MeetingCard.zone`).
    func zone(in calendar: Calendar, was: MeetingTime? = nil) -> String? {
        event.isFloating || when.isAllDay && was?.isAllDay != false ? nil : calendar.timeZone.identifier
    }

    /// `when`, as another time zone cuts the event; a day taken whole is that day in each.
    func when(in calendar: Calendar) -> MeetingTime {
        guard !when.isAllDay else { return when }
        let pieces = EventPiece.pieces(of: event, in: calendar)
        return pieces.indices.contains(index) ? pieces[index].when : when
    }

    /// What is from one moment to another, under a day, as a card has it: on the day it starts, to midnight at most.
    static func time(from start: Date, to end: Date, in calendar: Calendar) -> MeetingTime {
        let day = CivilDay(of: start, in: calendar), first = minute(of: start, in: calendar)
        let last = CivilDay(of: end, in: calendar) == day ? minute(of: end, in: calendar) : Slot.day
        return MeetingTime(day: day, slot: Slot(start: first, end: max(last, first + 1)))
    }

    static func minute(of moment: Date, in calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: moment)
        return parts.hour! * 60 + parts.minute!
    }
}
