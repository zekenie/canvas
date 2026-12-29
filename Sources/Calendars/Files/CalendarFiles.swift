import Canvas
import Scheduling
import SwiftUI

extension PluginRegistrar {
    /// File ▸ New from Calendar: Today, This Week and Sprint…. `lengths`: where the sprint's length last chosen is kept.
    mutating func newCalendars(_ hub: CalendarHub, kit: KitID, lengths: SprintLengths = .standard) {
        newFile("Today", in: CalendarFiles.menu) { CalendarFiles.today(hub.today, kit: kit) }
        newFile("This Week", in: CalendarFiles.menu) { CalendarFiles.week(of: hub.today, kit: kit) }
        newFile("Sprint…", in: CalendarFiles.menu) { done in SprintForm(hub: hub, kit: kit, lengths: lengths, done: done) }
    }

    /// The Settings pane: which calendars are shown.
    mutating func calendarSettings(_ hub: CalendarHub) {
        settingsPane(CalendarSettingsStyle.title) { CalendarSettingsView(hub: hub) }
    }
}

/// The files File ▸ New from Calendar makes.
@MainActor
enum CalendarFiles {
    static let menu = "New from Calendar"

    static func today(_ today: CivilDay, kit: KitID) -> NewFile { file(CalendarSpan(first: today, count: 1), kit: kit) }
    /// Monday to Sunday of the week a day is in.
    static func week(of day: CivilDay, kit: KitID) -> NewFile { file(CalendarSpan(first: day.monday, count: 7), kit: kit) }

    /// A file of a span's days, with the kit (`kit`, the Calendar kit) on. One day is the file's root; more are a card each on it. The meetings come as the calendar
    /// is read.
    static func file(_ span: CalendarSpan, kit: KitID) -> NewFile {
        NewFile(name: span.name, kits: [kit]) { transaction in
            transaction.setFileValue(CalendarSpanProperty.self, to: span)
            guard !span.isOneDay else { return }
            // The last behind, as the table of contents lists a board from its front.
            for day in span.days.reversed() {
                transaction.insert(ShapeRecord(id: CalendarID.day(day), DayCard(frame: WeekLayout.frame(of: day, in: span), day: day)))
            }
        }
    }
}
