import Canvas
import Foundation

/// What the cards say that no file keeps: the time it is, and what the calendar has of a meeting now. The calendar's own, unless who makes the
/// plugin hands over others, as tests and pictures do.
public struct CalendarFacts: Sendable {
    let now: @MainActor @Sendable (CalendarBoard) -> Date
    let event: @MainActor @Sendable (ShapeID, CalendarBoard) -> CalendarEvent?

    /// `event`: of a meeting's card, by its id.
    public init(now: @escaping @MainActor @Sendable (CalendarBoard) -> Date = { $0.now },
                event: @escaping @MainActor @Sendable (ShapeID, CalendarBoard) -> CalendarEvent? = { $1.event(of: $0) }) {
        self.now = now
        self.event = event
    }

    public static let live = CalendarFacts()
}
