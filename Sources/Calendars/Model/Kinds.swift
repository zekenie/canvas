import Canvas
import CanvasRPC
import CoreGraphics
import CryptoKit
import Foundation

// What a calendar's file keeps: which days it's of, a card for each day, and a card for each meeting, with its title, when it is and
// which calendar it's in. Who is in it, where, and what its invitation says are the calendar's, shown as they are now and never written
// (`CalendarEvent`).

/// The days a file is of (File ▸ New from Calendar), and when it last heard of them: one day's board is the file's root; more are a card
/// each on it. A file of no days, which any other is, has no first.
public struct CalendarSpan: Hashable, Sendable {
    public var first: CivilDay?
    public var count: Int
    /// When it was last written from the calendar. Once that is past its last day it is a record: nothing on it follows the calendar.
    public var heard: Date?
    /// The time zone the Mac was in then, by its identifier: its days ended when they did there.
    public var zone: String?

    public init(first: CivilDay?, count: Int, heard: Date? = nil, zone: String? = nil) {
        self.first = first
        self.count = first == nil ? 0 : min(max(count, 1), CalendarSpan.most)
        self.heard = heard
        self.zone = zone
    }

    /// As many days as a file may be of: 12 weeks.
    public static let most = 84

    public var days: [CivilDay] { first.map { first in (0..<count).map { first + $0 } } ?? [] }
    public var last: CivilDay? { first.map { $0 + (count - 1) } }
    public func contains(_ day: CivilDay) -> Bool { first.map { (0..<count).contains(day - $0) } ?? false }
    /// Whether its one day is the file's root.
    public var isOneDay: Bool { count == 1 }

    /// When its last day is over, by `calendar`'s time zone.
    public func end(in calendar: Calendar) -> Date? { last.map { ($0 + 1).start(in: calendar) } }
    /// Whether it still follows the calendar: it was last written before its last day was over where the Mac was then, so a record
    /// is still one on a Mac that has gone west, where that day isn't over yet.
    public func isFollowing(in calendar: Calendar) -> Bool {
        guard let end = end(in: calendar.inZone(zone)) else { return false }
        return heard.map { $0 < end } ?? true
    }
}

extension CalendarSpan: Codable, SchemaDescribed {
    private enum CodingKeys: String, CodingKey, CaseIterable { case first, count, heard, zone }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let heard = try values.decodeIfPresent(String.self, forKey: .heard).flatMap { try? Date($0, strategy: .iso8601) }
        self.init(first: try values.decodeIfPresent(CivilDay.self, forKey: .first), count: try values.decodeIfPresent(Int.self, forKey: .count) ?? 1, heard: heard,
                  zone: try values.decodeIfPresent(String.self, forKey: .zone))
        decoder.noteUnknownMembers(besides: CodingKeys.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encodeIfPresent(first, forKey: .first)
        try values.encode(count, forKey: .count)
        try values.encodeIfPresent(heard?.formatted(.iso8601), forKey: .heard)
        try values.encodeIfPresent(zone, forKey: .zone)
    }

    public static func schema(in definitions: inout SchemaDefinitions) -> JSONObject {
        ["type": "object", "description": "The days the file is of.", "required": ["count"], "properties": .object([
            "first": .object(CivilDay.schema(in: &definitions)),
            "count": ["type": "integer", "minimum": 0, "maximum": .number(Double(most))],
            "heard": ["type": "string", "format": "date-time", "description": "When it was last written from the calendar."],
            "zone": ["type": "string", "description": "The time zone it was written from.", "examples": ["America/New_York"]],
        ])]
    }
}

/// The file's span (`CalendarSpan`).
public enum CalendarSpanProperty {}

extension CalendarSpanProperty: FileProperty {
    public static let key: PropertyKey = "calendar-span"
    public static var defaultValue: CalendarSpan { CalendarSpan(first: nil, count: 0) }
}

/// A day, as a card that opens to its hours: one of a file of several days, which the calendar keeps (`CalendarID.keeps`), or one an agent
/// drew on any board, for a plan of its own, which follows no calendar.
public struct DayCard: BoxShapeProps {
    public static let kind: ShapeKind = "calendar-day"
    public static let properties = Properties<DayCard>(title: "Day") {
        Property("frame", \.frame).required()
        Property("day", \.day).description("Which day, as 2026-12-28.")
    }
    static let dayProperty = "day"
    public var frame: CGRect
    public var day: CivilDay?

    public init(frame: CGRect = .zero, day: CivilDay? = nil) {
        self.frame = frame
        self.day = day
    }
    public init() { self.init(frame: .zero) }
}

/// What became of a meeting that isn't where its card is any more, which stays because something is on it.
public enum MeetingOff: Hashable, Sendable {
    /// Cancelled, declined or deleted: no longer on the calendar.
    case cancelled
    /// Moved to a day the file isn't of.
    case moved(to: CivilDay)

    public init?(_ text: String) {
        if text == "cancelled" { self = .cancelled; return }
        guard text.hasPrefix("moved "), let day = CivilDay(String(text.dropFirst(6))) else { return nil }
        self = .moved(to: day)
    }

    public var text: String {
        switch self {
        case .cancelled: "cancelled"
        case .moved(let day): "moved \(day.text)"
        }
    }
}

extension MeetingOff: Codable, SchemaDescribed {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let off = MeetingOff(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "is neither \"cancelled\" nor \"moved\" and a day")
        }
        self = off
    }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
    public static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "string", "pattern": .string("^(cancelled|moved \(CivilDay.pattern))$"), "examples": ["cancelled", "moved 2027-01-04"]]
    }
}

/// A meeting, on the board of its day, at its hours: where the calendar has it, with a board of its own that is anybody's. A meeting over
/// several days has a card on each.
public struct MeetingCard: BoxShapeProps {
    public static let kind: ShapeKind = "meeting"
    /// `name` and `calendarColor`, not `title` and `color`: `title:` is one of the drawing language's own keys, and `color` is Colors' property, which a
    /// person sets. A meeting has neither.
    public static let properties = Properties<MeetingCard>(title: "Meeting") {
        Property("frame", \.frame).required()
        Property("name", \.name).readOnly().description("What the calendar calls it.")
        Property("when", \.when).readOnly().description("When it is.")
        Property("was", \.was).readOnly().description("When it was, before the calendar last moved it.")
        Property("zone", \.zone).readOnly().description("The time zone those times are in.")
        Property("calendar", \.calendar).readOnly().description("The calendar it's in.")
        Property("calendarColor", \.calendarColor).readOnly().description("That calendar's color.")
        Property("off", \.off).readOnly().description("What became of it, once it isn't here on the calendar any more.")
        Property("event", \.event).readOnly().description("Which event of the calendar's it is.")
        Property("made", \.made).readOnly().description("Which it was as its card was made, which its id is from.")
    }
    public var frame: CGRect
    public var name: String
    public var when: MeetingTime?
    public var was: MeetingTime?
    /// By its identifier, on each card, as one that's locked keeps the times it had where the others go on; nil for times that are the same
    /// wherever the Mac is: all day, or in no time zone.
    public var zone: String?
    public var calendar: String
    /// `#1BADF8`.
    public var calendarColor: String
    public var off: MeetingOff?
    /// `EventKey.text`.
    public var event: String
    public var made: String

    public init(frame: CGRect = .zero, name: String = "", when: MeetingTime? = nil, was: MeetingTime? = nil, zone: String? = nil, calendar: String = "",
                calendarColor: String = "", off: MeetingOff? = nil, event: String = "", made: String = "") {
        self.frame = frame
        self.name = name
        self.when = when
        self.was = was
        self.zone = zone
        self.calendar = calendar
        self.calendarColor = calendarColor
        self.off = off
        self.event = event
        self.made = made
    }
    public init() { self.init(frame: .zero) }
}

/// What the calendar says of a meeting, on the meeting's own board, at its top left: its title, when and where it is, who is in it and what
/// its invitation says, all of it as the calendar has it now. It keeps none of it, but which meeting's it is.
public struct MeetingDetails: BoxShapeProps {
    public static let kind: ShapeKind = "meeting-details"
    public static let properties = Properties<MeetingDetails>(title: "Meeting Details") {
        Property("frame", \.frame).required()
        Property("made", \.made).readOnly().description("Which meeting's it is, as its card was made.")
    }
    public var frame: CGRect
    public var made: String
    public init(frame: CGRect = .zero, made: String = "") {
        self.frame = frame
        self.made = made
    }
    public init() { self.init(frame: .zero) }
}

/// Ids the calendar's cards have: from what they are, so the same card on every reading, and after an undo, is the same shape; and which
/// is the calendar's own is told by its id alone, so a copy somebody pasted is an ordinary card of theirs.
public enum CalendarID {
    public static func day(_ day: CivilDay) -> ShapeID { id("day", day.text) }
    public static func meeting(made: String) -> ShapeID { id("meeting", made) }
    public static func details(made: String) -> ShapeID { id("meeting-details", made) }

    private static func id(_ what: String, _ name: String) -> ShapeID {
        var bytes = Array(SHA256.hash(data: Data("infinite-canvas/calendar/\(what)/\(name)".utf8)).prefix(16))
        // A name-based UUID (version 8, RFC 9562: the app's own hash).
        bytes[6] = bytes[6] & 0x0F | 0x80
        bytes[8] = bytes[8] & 0x3F | 0x80
        return ShapeID(bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) })
    }

    /// Whether the calendar keeps the shape: it's where the calendar says, as it says, and nobody else's to change. A meeting the
    /// calendar no longer has here (`off`) is the person's, to move or delete.
    public static func keeps(_ record: AnyShapeRecord) -> Bool {
        switch record.kind {
        case DayCard.kind: record.typed(as: DayCard.self)?.props.day.map { day($0) == record.id } ?? false
        case MeetingCard.kind: record.typed(as: MeetingCard.self).map { $0.props.off == nil && meeting(made: $0.props.made) == record.id } ?? false
        case MeetingDetails.kind: record.typed(as: MeetingDetails.self).map { details(made: $0.props.made) == record.id } ?? false
        default: false
        }
    }
}
