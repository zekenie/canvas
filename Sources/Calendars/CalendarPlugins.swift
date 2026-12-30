import Canvas
import Foundation
import Scheduling

/// The kit's cards, a day's, a meeting's and what a meeting's board says of it, a day's hours, and Today. A card on a board stays drawn, and
/// where the calendar has it, with the kit off.
public struct CalendarCardsPlugin: ListedPlugin {
    let facts: CalendarFacts

    public init() { self.init(facts: .live) }
    /// `facts`: what the cards say of the calendar and the time, by hand.
    public init(facts: CalendarFacts) { self.facts = facts }
    public var id: PluginID { .calendarCards }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.join(CalendarKit.self)
        registrar.days(facts)
        registrar.meetings()
        registrar.dayHours()
        registrar.today()
        registrar.putOnCalendar()
        // Where the calendar has them, as it has them, and everybody's to write on.
        registrar.readOnlyShapes(leavingBoardsOpen: true) { CalendarID.keeps($0) || $0.onCalendar?.hasGuests == true }
    }
}

/// What reads the calendar, for every file, whatever kits are on in it: one hub for the whole app, which each editor reads
/// (`editor.calendar`), the files it can start, and its Settings pane. It is in no kit, so a file of some days goes on following the
/// calendar with the kit turned off: its cards are the calendar's still, and nobody else could put them right. Made from nothing it reads
/// the Mac's calendars, so anything but the app hands over a calendar of its own.
public struct CalendarPlugin: OutwardPlugin {
    let hub: CalendarHub

    public init() { self.init(hub: .standard()) }
    public init(hub: CalendarHub) { self.hub = hub }

    public var id: PluginID { .calendar }

    public func register(into registrar: inout PluginRegistrar) {
        let hub = hub
        registrar.declare(file: CalendarSpanProperty.self)
        registrar.declare(file: BlockLinksProperty.self)
        registrar.declare(OnCalendarProperty.self)
        // Whatever can be planned can be put on a calendar, as it's planned.
        registrar.forShapes(holding: SlotProperty.self) { $0.optIn(to: OnCalendarProperty.self) }
        registrar.service { CalendarBoard(hub: hub, editor: $0) }
        registrar.hours { board, editor in editor.calendar?.hours(on: board) }
        registrar.newCalendars(hub, kit: CalendarKit.id)
        registrar.calendarSettings(hub)
    }
}
