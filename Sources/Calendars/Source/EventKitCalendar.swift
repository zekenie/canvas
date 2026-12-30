import EventKit
import Foundation

/// The Mac's own calendars (EventKit): the person's accounts, as Calendar has them. It reads them, and writes an event only for a block
/// the person put on one (`write`), found again by its key and looked at before anything of it is changed. Made as the app starts and by
/// Quick Look, so making it touches nothing: the store is made as the calendar is first asked for or read.
///
/// All of it is on one queue of its own, since a reading holds its thread until the calendar has answered. No object of EventKit's is
/// kept past a call: each is only good until the calendar next changes. What is decided about an event is in `EventFacts`.
public actor EventKitCalendar {
    private let queue = DispatchSerialQueue(label: "calendar")
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private var store: EKEventStore?
    /// The time zone the store last read in: an event in none comes in the Mac's, and the store keeps what it has read.
    private var zone: String?

    public init() {}

    private func opened() -> EKEventStore {
        if let store { return store }
        let new = EKEventStore()
        store = new
        return new
    }

    private static var allowed: CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: .notAsked
        case .fullAccess: .allowed
        // Adding events alone, which this never asks for, lets nothing be read.
        case .denied, .restricted, .writeOnly: .refused
        @unknown default: .refused
        }
    }

    private static func facts(of event: EKEvent, in calendar: CalendarName) -> EventFacts {
        var facts = EventFacts(serverID: event.calendarItemExternalIdentifier, itemID: event.calendarItemIdentifier, calendar: calendar, title: event.title, start: event.startDate,
                               end: event.endDate)
        (facts.isAllDay, facts.isFloating, facts.isCancelled) = (event.isAllDay, event.timeZone == nil, event.status == .canceled)
        (facts.repeats, facts.isDetached, facts.occurrence) = (event.hasRecurrenceRules, event.isDetached, event.occurrenceDate)
        (facts.place, facts.notes, facts.url) = (event.location, event.hasNotes ? event.notes : nil, event.url)
        facts.organizer = event.organizer.map(person)
        if event.hasAttendees { facts.attendees = (event.attendees ?? []).map(person) }
        return facts
    }

    private static func name(of calendar: EKCalendar) -> CalendarName {
        let isSubscribed = calendar.isSubscribed || calendar.type == .subscription || calendar.type == .birthday
        return CalendarName(id: calendar.calendarIdentifier, title: calendar.title, color: ColorText.of(calendar.cgColor), isSubscribed: isSubscribed,
                            isWritable: !isSubscribed && calendar.allowsContentModifications, account: calendar.source?.title ?? "")
    }

    /// The event a change is of, if it still says what it's to: looked for at the time it's to be at, so one of a series is that one.
    private func event(_ key: EventKey, saying words: EventWords, in store: EKEventStore) -> EKEvent? {
        guard let calendar = store.calendar(withIdentifier: words.calendar) else { return nil }
        let name = Self.name(of: calendar)
        return store.events(matching: store.predicateForEvents(withStart: words.start, end: words.end, calendars: [calendar])).first { event in
            guard let facts = Self.facts(of: event, in: name).event(in: .current) else { return false }
            return facts.key == key && facts.isAs(words)
        }
    }

    private static func person(_ person: EKParticipant) -> EventFacts.Person {
        let status: EventFacts.Person.Status = switch person.participantStatus {
        case .unknown: .unknown
        case .pending: .pending
        case .accepted: .accepted
        case .declined: .declined
        case .tentative: .tentative
        case .delegated: .delegated
        case .completed: .completed
        case .inProcess: .inProcess
        @unknown default: .unknown
        }
        return EventFacts.Person(name: person.name, address: person.url, isThing: person.participantType == .room || person.participantType == .resource, status: status,
                                 isMe: person.isCurrentUser)
    }
}

extension EventKitCalendar: CalendarSource {
    public func access() -> CalendarAccess { Self.allowed }

    public func askForAccess() async -> CalendarAccess {
        guard Self.allowed == .notAsked else { return Self.allowed }
        let store = opened()
        await withCheckedContinuation { done in store.requestFullAccessToEvents { _, _ in done.resume() } }
        // One made before the answer goes on having no calendars.
        store.reset()
        return Self.allowed
    }

    public func reading(from: Date, to: Date, also: Set<EventKey>, hiding: Set<String>) -> CalendarReading? {
        guard Self.allowed == .allowed else { return nil }
        let store = opened()
        NSTimeZone.resetSystemTimeZone()
        let here = Calendar.current
        if let zone, zone != here.timeZone.identifier { store.reset() }
        zone = here.timeZone.identifier

        let all = store.calendars(for: .event)
            .map { calendar in
                (calendar, account: calendar.source?.title ?? "",
                 name: Self.name(of: calendar))
            }
            .sorted { ($0.name.isSubscribed ? 1 : 0, $0.account, $0.name.title, $0.name.id) < ($1.name.isSubscribed ? 1 : 0, $1.account, $1.name.title, $1.name.id) }
        let shown = all.filter { !hiding.contains($0.name.id) }, names = Dictionary(shown.map { ($0.name.id, $0.name) }, uniquingKeysWith: { first, _ in first })

        var events: [CalendarEvent] = [], read: Set<[String]> = []
        func take(_ event: EKEvent, where isWanted: (CalendarEvent) -> Bool = { _ in true }) {
            guard let name = event.calendar.flatMap({ names[$0.calendarIdentifier] }), let event = Self.facts(of: event, in: name).event(in: here), isWanted(event),
                  read.insert([event.key.text, name.id]).inserted else { return }
            events.append(event)
        }
        // None to search is every one, to EventKit.
        if !shown.isEmpty {
            for piece in Stretch.pieces(from: from, to: to) {
                store.events(matching: store.predicateForEvents(withStart: piece.from, end: piece.to, calendars: shown.map(\.0))).forEach { take($0) }
            }
            let there = Set(events.map(\.key)), missing = also.subtracting(there)
            var moved: Set<EventKey> = [], searched: [String: EKCalendar] = [:]
            for key in missing {
                let (name, isOccurrence) = key.event
                let found = store.calendarItems(withExternalIdentifier: name).compactMap { $0 as? EKEvent }
                found.forEach { take($0) { $0.key == key } }
                guard isOccurrence, !events.contains(where: { $0.key == key }) else { continue }
                for event in found { if let calendar = event.calendar, names[calendar.calendarIdentifier] != nil { searched[calendar.calendarIdentifier] = calendar } }
                moved.insert(key)
            }
            if !moved.isEmpty, !searched.isEmpty {
                let around = Stretch.around(from: from, to: to)
                for piece in Stretch.pieces(from: around.from, to: around.to) {
                    store.events(matching: store.predicateForEvents(withStart: piece.from, end: piece.to, calendars: Array(searched.values))).forEach { take($0) { moved.contains($0.key) } }
                }
            }
        }
        return CalendarReading(calendars: all.map(\.name), hidden: hiding, events: events, moment: from)
    }

    public func write(_ change: CalendarChange) -> CalendarAnswer {
        guard Self.allowed == .allowed else { return .refused }
        let store = opened()
        func home(_ words: EventWords) -> EKCalendar? {
            store.calendar(withIdentifier: words.calendar).flatMap { $0.allowsContentModifications ? $0 : nil }
        }
        func say(_ words: EventWords, in calendar: EKCalendar, on event: EKEvent) {
            if event.calendar?.calendarIdentifier != calendar.calendarIdentifier { event.calendar = calendar }
            if event.title != words.title { event.title = words.title }
            (event.startDate, event.endDate) = (words.start, words.end)
        }
        func key(of event: EKEvent) -> EventKey? {
            event.calendar.map { Self.facts(of: event, in: Self.name(of: $0)).key(in: .current) }
        }
        do {
            switch change {
            case .make(let words):
                guard let calendar = home(words) else { return .refused }
                let event = EKEvent(eventStore: store)
                event.timeZone = .current
                say(words, in: calendar, on: event)
                try store.save(event, span: .thisEvent, commit: true)
                return .done(key(of: event))
            case .change(let name, let from, let to):
                guard let event = event(name, saying: from, in: store) else { return .stale }
                guard home(from) != nil, let calendar = home(to) else { return .refused }
                guard event.calendar.source?.sourceIdentifier != calendar.source?.sourceIdentifier else {
                    say(to, in: calendar, on: event)
                    try store.save(event, span: .thisEvent, commit: true)
                    return .done(key(of: event))
                }
                // No event goes from one account to another: one like it is made there, with what somebody wrote on it since, and this one goes,
                // both or neither.
                let copy = EKEvent(eventStore: store)
                (copy.timeZone, copy.location, copy.notes, copy.url) = (event.timeZone, event.location, event.notes, event.url)
                copy.alarms = event.alarms?.compactMap { $0.copy() as? EKAlarm }
                say(to, in: calendar, on: copy)
                try store.save(copy, span: .thisEvent, commit: false)
                try store.remove(event, span: .thisEvent, commit: false)
                try store.commit()
                return .done(key(of: copy))
            case .remove(let name, let from):
                guard let event = event(name, saying: from, in: store) else { return .stale }
                guard home(from) != nil else { return .refused }
                try store.remove(event, span: .thisEvent, commit: true)
                return .done(nil)
            }
        } catch {
            // What it was half way through is forgotten, or the next save would write it.
            store.reset()
            return .refused
        }
    }

    public nonisolated var changes: AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { listener in
            let listening = Task {
                for await _ in NotificationCenter.default.notifications(named: .EKEventStoreChanged).map({ _ in () }) { listener.yield() }
            }
            listener.onTermination = { _ in listening.cancel() }
        }
    }
}
