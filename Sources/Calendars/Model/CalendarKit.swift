import Canvas

/// The Calendar kit: File ▸ Kits ▸ Calendar, on in every file File ▸ New from Calendar makes.
public enum CalendarKit {}

extension CalendarKit: Kit {
    public static let id: KitID = "calendar"
    public static var title: String { "Calendar" }
}

extension PluginID {
    public static let calendar: PluginID = "calendar"
    public static let calendarCards: PluginID = "calendar-cards"
}
