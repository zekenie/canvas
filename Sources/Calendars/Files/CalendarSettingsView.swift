import Canvas
import SwiftUI

@MainActor
enum CalendarSettingsStyle {
    static let title = "Calendar"
    static let access = "Access"
    static let allow = "Allow…"
    static let openSettings = "Open System Settings…"
    static let refused = "Refused"
    static let subscribed = "Subscribed"
    static let none = "No calendars"
    static let width: CGFloat = 480
    static let rowHeight: CGFloat = 26
    static let tableInset: CGFloat = 10
    /// As many rows as show before the list scrolls.
    static let rowsShown = 8
}

/// The Settings window's Calendar pane: whether the app may read the calendar, and which calendars are shown.
struct CalendarSettingsView: View {
    let hub: CalendarHub

    var body: some View {
        CalendarSettingsPane(access: hub.access, calendars: hub.calendars, hidden: hub.hidden,
                             ask: { hub.askForAccess() }, show: { hub.show($0, $1) })
            // With no file open, nothing else has asked.
            .onAppear { hub.readCalendars() }
    }
}

/// The pane, of what it's handed. The calendars are one stop: ↑ and ↓ go through them, Space shows one or leaves it out, whether or
/// not macOS's Keyboard navigation is on.
public struct CalendarSettingsPane: View {
    let access: CalendarAccess?
    let calendars: [CalendarName]
    let hidden: Set<String>
    let ask: @MainActor () -> Void
    let show: @MainActor (CalendarName, Bool) -> Void

    public init(access: CalendarAccess?, calendars: [CalendarName], hidden: Set<String>, ask: @escaping @MainActor () -> Void,
                show: @escaping @MainActor (CalendarName, Bool) -> Void) {
        self.access = access
        self.calendars = calendars
        self.hidden = hidden
        self.ask = ask
        self.show = show
    }

    @Environment(\.settingsPaneTakesFocus) private var takesFocus

    public var body: some View {
        Form {
            Section(CalendarSettingsStyle.title) {
                switch access {
                case nil:
                    LabeledContent(CalendarSettingsStyle.access) { ProgressView().controlSize(.small) }
                case .notAsked:
                    LabeledContent(CalendarSettingsStyle.access) { Button(CalendarSettingsStyle.allow, action: ask) }
                case .refused:
                    LabeledContent(CalendarSettingsStyle.access) {
                        Text(CalendarSettingsStyle.refused)
                        Button(CalendarSettingsStyle.openSettings, action: ask)
                    }
                case .allowed:
                    if calendars.isEmpty {
                        Text(CalendarSettingsStyle.none).foregroundStyle(.secondary)
                    } else {
                        CalendarList(calendars: calendars, hidden: hidden, takesFocus: takesFocus, show: show)
                            .frame(height: CalendarList.height(of: calendars))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: CalendarSettingsStyle.width)
        .fixedSize(horizontal: false, vertical: true)
    }
}
