import Foundation

/// Which calendars the person said to show, and which to leave out, kept in the app's preferences by the Mac's own ids. One they said
/// nothing of goes by what it is: birthdays and holidays are left out.
@MainActor
public struct CalendarChoices {
    let read: () -> [String: Bool]
    let write: ([String: Bool]) -> Void

    public init(read: @escaping () -> [String: Bool], write: @escaping ([String: Bool]) -> Void) {
        self.read = read
        self.write = write
    }

    /// The app's.
    public static func kept(in defaults: UserDefaults) -> CalendarChoices {
        let key = "CalendarsShown"
        return CalendarChoices(read: { defaults.dictionary(forKey: key)?.compactMapValues { $0 as? Bool } ?? [:] }, write: { defaults.set($0, forKey: key) })
    }

    /// A test's, and a pretend calendar's: gone with the hub.
    public static var memory: CalendarChoices {
        var choices: [String: Bool] = [:]
        return CalendarChoices(read: { choices }, write: { choices = $0 })
    }

    /// Those left out.
    static func hidden(_ calendars: [CalendarName], by choices: [String: Bool]) -> Set<String> {
        Set(choices.filter { !$0.value }.keys).union(calendars.filter { $0.isSubscribed && choices[$0.id] == nil }.map(\.id))
    }
}
