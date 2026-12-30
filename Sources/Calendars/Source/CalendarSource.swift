import Foundation

/// Whether the app may read the Mac's calendars.
public enum CalendarAccess: Equatable, Sendable {
    /// The person hasn't been asked.
    case notAsked
    case allowed
    /// Refused, by the person or by whoever manages the Mac; System Settings alone changes it.
    case refused
}

/// What the kit asks of the calendar: what's on it, and one event at a time, for a block the person put there (`write`), which is all that
/// is ever changed. The app's is the Mac's own calendars (EventKit); a test's, and a demonstration's, is a pretend one (`PretendCalendar`).
public protocol CalendarSource: Sendable {
    func access() async -> CalendarAccess
    /// Asks the person, if they haven't been: macOS shows its question, once ever.
    func askForAccess() async -> CalendarAccess
    /// The calendars, but for those hidden (by id), and their events that touch a stretch of time; and, wherever they are now, the events
    /// `also` names, which the stretch may not have any more. Cancelled and declined ones are left out. Nil where it couldn't be read.
    func reading(from: Date, to: Date, also: Set<EventKey>, hiding: Set<String>) async -> CalendarReading?
    /// Makes, changes or removes one event, and of a series that one alone. It looks first: an event that isn't as the change says it is
    /// (`from`), or that others are asked to, is left as it is. No event but one an earlier `write` made is ever named here.
    func write(_ change: CalendarChange) async -> CalendarAnswer
    /// Yields each time something on the calendar changed, whatever it was.
    var changes: AsyncStream<Void> { get }
}
