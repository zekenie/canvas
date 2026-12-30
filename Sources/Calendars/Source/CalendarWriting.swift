/// A change made to a calendar whose events are all known: a pretend one's.
enum CalendarWriting {
    static func write(_ change: CalendarChange, to events: inout [CalendarEvent], of calendars: [CalendarName], naming name: () -> EventKey) -> CalendarAnswer {
        func home(_ words: EventWords) -> CalendarName? { calendars.first { $0.id == words.calendar && $0.isWritable } }
        switch change {
        case .make(let words):
            guard let home = home(words) else { return .refused }
            let key = name()
            events.append(CalendarEvent(key: key, calendar: home, title: words.title, start: words.start, end: words.end))
            return .done(key)
        case .change(let key, let from, let to):
            guard let index = events.firstIndex(where: { $0.key == key && $0.isAs(from) }) else { return .stale }
            guard home(from) != nil, let home = home(to) else { return .refused }
            (events[index].calendar, events[index].title, events[index].start, events[index].end) = (home, to.title, to.start, to.end)
            return .done(key)
        case .remove(let key, let from):
            guard let index = events.firstIndex(where: { $0.key == key && $0.isAs(from) }) else { return .stale }
            guard home(from) != nil else { return .refused }
            events.remove(at: index)
            return .done(nil)
        }
    }
}
