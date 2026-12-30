import Canvas
import CanvasRPC
import Foundation
import Scheduling

// A block of a day's hours put on one of the person's own calendars: which one, on the block, theirs to say and undo; and, for the
// file, which event it is and what the two last agreed on, which nobody undoes. Told apart so, an undo of the first is seen as the
// person's change it is, and never mistaken for the calendar's.

/// Which of the person's calendars a block is on.
public struct OnCalendar: Hashable, Sendable {
    /// The shape it was said of. A copy says the same, and is on no calendar.
    public var block: ShapeID
    /// `CalendarName.id`, the Mac's own.
    public var calendar: String
    /// What the calendar is called, which finds it on another Mac.
    public var name: String
    /// `#1BADF8`.
    public var color: String
    /// Whether others are asked to its event: it stays where that is, as a meeting does, since moving it would write to them.
    public var hasGuests: Bool

    public init(_ block: ShapeID, _ calendar: CalendarName, hasGuests: Bool = false) {
        (self.block, self.calendar, name, color, self.hasGuests) = (block, calendar.id, calendar.title, calendar.color, hasGuests)
    }
}

extension OnCalendar: Codable, SchemaDescribed {
    private enum CodingKeys: String, CodingKey, CaseIterable { case block, calendar, name, color, hasGuests }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        block = try values.decode(ShapeID.self, forKey: .block)
        calendar = try values.decode(String.self, forKey: .calendar)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        color = try values.decodeIfPresent(String.self, forKey: .color) ?? ""
        hasGuests = try values.decodeIfPresent(Bool.self, forKey: .hasGuests) ?? false
        decoder.noteUnknownMembers(besides: CodingKeys.self)
    }

    public static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "object", "required": ["block", "calendar"], "properties": .object([
            "block": ["type": "string", "format": "uuid", "description": "The shape it was said of: a copy is on no calendar."],
            "calendar": ["type": "string", "description": "The Mac's own name for the calendar."],
            "name": ["type": "string", "description": "What the calendar is called.", "default": "", "examples": ["Work"]],
            "color": ["type": "string", "description": "That calendar's color.", "default": "", "examples": ["#1BADF8"]],
            "hasGuests": ["type": "boolean", "description": "Whether others are asked to its event.", "default": false],
        ])]
    }
}

/// `on-calendar`: only the person gives a shape one, by hand (Put on Calendar), and nothing drawn does.
public enum OnCalendarProperty {}

extension OnCalendarProperty: ShapeProperty {
    public static let key: PropertyKey = "on-calendar"
    public static var defaultValue: OnCalendar? { nil }
    public static var keywords: PropertyKeywords<OnCalendar> { PropertyKeywords().readOnly().description("Which of the person's calendars it is on.") }
}

extension AnyShapeRecord {
    /// Which calendar a block is on: one that has a time, and isn't a copy of one that is.
    public var onCalendar: OnCalendar? {
        guard let on = self[OnCalendarProperty.self], on.block == id, self[SlotProperty.self] != nil else { return nil }
        return on
    }
}

/// A block's event, and what each said as the two last agreed: what one says now that it didn't then is what changed there.
public struct BlockLink: Equatable, Sendable {
    public var block: ShapeID
    /// `EventKey.text`; nil from before it is made until that's heard of, which a file closed in between never does: the next reading
    /// finds it by what it says.
    public var event: String?
    /// `CalendarName.id`, and its title, for another Mac.
    public var calendar: String
    public var calendarName: String

    /// What the block was called; nil for one with no name, and for one whose name isn't the person's to give.
    public var name: String?
    public var when: MeetingTime
    /// The time zone `when` is in.
    public var zone: String

    /// What the event was called, and when it was.
    public var title: String
    public var start: Date
    public var end: Date
}

extension BlockLink: Codable, SchemaDescribed {
    private enum CodingKeys: String, CodingKey, CaseIterable { case block, event, calendar, calendarName, name, when, zone, title, start, end }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func moment(_ key: CodingKeys) throws -> Date {
            guard let date = try? Date(values.decode(String.self, forKey: key), strategy: .iso8601) else {
                throw DecodingError.dataCorruptedError(forKey: key, in: values, debugDescription: "isn't a moment (2026-12-28T14:00:00Z)")
            }
            return date
        }
        block = try values.decode(ShapeID.self, forKey: .block)
        event = try values.decodeIfPresent(String.self, forKey: .event)
        calendar = try values.decode(String.self, forKey: .calendar)
        calendarName = try values.decodeIfPresent(String.self, forKey: .calendarName) ?? ""
        name = try values.decodeIfPresent(String.self, forKey: .name)
        when = try values.decode(MeetingTime.self, forKey: .when)
        zone = try values.decode(String.self, forKey: .zone)
        title = try values.decodeIfPresent(String.self, forKey: .title) ?? ""
        (start, end) = (try moment(.start), try moment(.end))
        decoder.noteUnknownMembers(besides: CodingKeys.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(block, forKey: .block)
        try values.encodeIfPresent(event, forKey: .event)
        try values.encode(calendar, forKey: .calendar)
        try values.encode(calendarName, forKey: .calendarName)
        try values.encodeIfPresent(name, forKey: .name)
        try values.encode(when, forKey: .when)
        try values.encode(zone, forKey: .zone)
        try values.encode(title, forKey: .title)
        try values.encode(start.formatted(.iso8601), forKey: .start)
        try values.encode(end.formatted(.iso8601), forKey: .end)
    }

    public static func schema(in definitions: inout SchemaDefinitions) -> JSONObject {
        ["type": "object", "required": ["block", "calendar", "when", "zone", "start", "end"], "properties": .object([
            "block": ["type": "string", "format": "uuid"],
            "event": ["type": "string", "description": "Which event of the calendar's it is."],
            "calendar": ["type": "string", "description": "The Mac's own name for the calendar."],
            "calendarName": ["type": "string", "default": ""],
            "name": ["type": "string", "description": "What the block was called as the two last agreed."],
            "when": .object(MeetingTime.schema(in: &definitions)),
            "zone": ["type": "string", "examples": ["America/New_York"]],
            "title": ["type": "string", "description": "What the event was called then.", "default": ""],
            "start": ["type": "string", "format": "date-time"],
            "end": ["type": "string", "format": "date-time"],
        ])]
    }
}

/// The file's `BlockLink`s, one a block, in the order of the blocks' ids: written from outside the file alone, so no step has them.
public enum BlockLinksProperty {}

extension BlockLinksProperty: FileProperty {
    public static let key: PropertyKey = "calendar-blocks"
    public static var defaultValue: [BlockLink] { [] }
}
