import Canvas
import CanvasRPC
import CoreGraphics
import Foundation

/// A stretch of a day, to the minute: when a shape is planned for, and when a meeting is. Which day it's of is the board's it's on, so
/// it says none. Stored and written as `10:30-11:30`.
public struct Slot: Hashable, Sendable {
    /// Minutes past midnight, 0 to 1439.
    public let start: Int
    /// Minutes past midnight, after `start`, 1440 at most.
    public let end: Int

    /// Kept within the day, a minute long at least.
    public init(start: Int, end: Int) {
        self.start = min(max(start, 0), Slot.day - 1)
        self.end = min(max(end, self.start + 1), Slot.day)
    }

    public init(start: Int, minutes: Int) { self.init(start: start, end: start + minutes) }

    /// Nil where `text` isn't one, `10:30-11:30`.
    public init?(_ text: String) {
        let ends = text.split(separator: "-", omittingEmptySubsequences: false).map(Slot.minute)
        guard ends.count == 2, let start = ends[0], let end = ends[1], start < end, end <= Slot.day else { return nil }
        self.init(start: start, end: end)
    }

    public var minutes: Int { end - start }
    public var text: String { "\(Slot.clock(start))-\(Slot.clock(end))" }

    public static let day = 24 * 60
    /// What a slot given by hand starts and ends on: the quarter hour.
    public static let step = 15
    /// How long one given by hand is until it's said.
    public static let usual = 60

    public func overlaps(_ other: Slot) -> Bool { start < other.end && other.start < end }

    /// The slot as long as this one that starts on the quarter hour nearest `minute`, all of it within the day.
    public func moved(toStartAt minute: CGFloat) -> Slot { Slot.starting(at: minute, minutes: minutes) }

    public static func starting(at minute: CGFloat, minutes: Int = usual) -> Slot {
        let nearest = Int((minute / CGFloat(step)).rounded()) * step
        return Slot(start: min(max(nearest, 0), max(day - minutes, 0)), minutes: minutes)
    }

    /// `09:05`, for a minute of the day.
    static func clock(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }

    static func minute<S: StringProtocol>(_ text: S) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ $0.utf8.count == 2 && $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let hour = Int(parts[0]), let minute = Int(parts[1]), minute < 60, hour * 60 + minute <= day else { return nil }
        return hour * 60 + minute
    }

    public static let pattern = "[0-2][0-9]:[0-5][0-9]-[0-2][0-9]:[0-5][0-9]"
}

extension Slot: Codable, SchemaDescribed, CustomStringConvertible {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let slot = Slot(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "isn't a time of day (10:30-11:30)")
        }
        self = slot
    }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
    public static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "string", "pattern": .string("^\(pattern)$"), "examples": ["10:30-11:30"]]
    }
    public var description: String { text }
}

/// The slot a shape has, of a kind that can be scheduled (`schedulable()`): none until it's put on a day's hours.
public enum SlotProperty {}

extension SlotProperty: ShapeProperty {
    public static let key: PropertyKey = "time-slot"
    public static var defaultValue: Slot? { nil }
    public static var keywords: PropertyKeywords<Slot> { PropertyKeywords().description("When in its day it's planned for, on a board with a day's hours.") }
}
