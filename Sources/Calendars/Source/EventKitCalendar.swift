import EventKit
import Foundation

/// The Mac's own calendars (EventKit): the person's accounts, as Calendar has them. It asks to read them and nothing more, though macOS
/// has no such permission, only full access. Made as the app starts and by Quick Look, so making it touches nothing: the store is made
/// as the calendar is first asked for or read.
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
                 name: CalendarName(id: calendar.calendarIdentifier, title: calendar.title, color: ColorText.of(calendar.cgColor),
                                    isSubscribed: calendar.isSubscribed || calendar.type == .subscription || calendar.type == .birthday))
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

    public nonisolated var changes: AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { listener in
            let listening = Task {
                for await _ in NotificationCenter.default.notifications(named: .EKEventStoreChanged).map({ _ in () }) { listener.yield() }
            }
            listener.onTermination = { _ in listening.cancel() }
        }
    }
}
