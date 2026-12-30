import Foundation
import os

/// A calendar for tests and demonstrations: what's on it is what is put there (`events`, `calendars`), and a change is told as the Mac's
/// calendar tells one. Never reads the person's calendar, nor asks to.
public final class PretendCalendar: CalendarSource {
    private struct State {
        var access = CalendarAccess.allowed
        /// What the person answers when they're asked.
        var answer = CalendarAccess.allowed
        var calendars: [CalendarName] = []
        var events: [CalendarEvent] = []
        var listeners: [AsyncStream<Void>.Continuation] = []
        var readings = 0
        var writes: [CalendarChange] = []
        var made = 0
        var refuses = false
        var renames = false
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    public init(calendars: [CalendarName] = [], events: [CalendarEvent] = [], access: CalendarAccess = .allowed) {
        state.withLock {
            $0.calendars = calendars
            $0.events = events
            $0.access = access
        }
    }

    public var events: [CalendarEvent] {
        get { state.withLock { $0.events } }
        set { change { $0.events = newValue } }
    }
    public var calendars: [CalendarName] {
        get { state.withLock { $0.calendars } }
        set { change { $0.calendars = newValue } }
    }
    /// What the person has answered; and what they will, once they're asked.
    public var given: CalendarAccess {
        get { state.withLock { $0.access } }
        set { change { $0.access = newValue } }
    }
    public var willAnswer: CalendarAccess {
        get { state.withLock { $0.answer } }
        set { state.withLock { $0.answer = newValue } }
    }
    /// How often it has been read.
    public var readings: Int { state.withLock { $0.readings } }
    /// What it was asked to write, in order, whatever came of it.
    public var writes: [CalendarChange] { state.withLock { $0.writes } }
    /// Whether it does nothing it's asked, as a calendar whose account won't.
    public var refuses: Bool {
        get { state.withLock { $0.refuses } }
        set { state.withLock { $0.refuses = newValue } }
    }
    /// Whether each event it makes is under another key by the next reading, as one's name on its server may come later than it does.
    public var renames: Bool {
        get { state.withLock { $0.renames } }
        set { state.withLock { $0.renames = newValue } }
    }

    private func change(_ body: @Sendable (inout State) -> Void) {
        let listeners = state.withLock { state in
            body(&state)
            return state.listeners
        }
        for listener in listeners { listener.yield() }
    }

    public func access() async -> CalendarAccess { given }

    public func askForAccess() async -> CalendarAccess {
        state.withLock { state in
            if state.access == .notAsked { state.access = state.answer }
            return state.access
        }
    }

    public func reading(from: Date, to: Date, also: Set<EventKey>, hiding: Set<String>) async -> CalendarReading? {
        state.withLock { state in
            guard state.access == .allowed else { return nil }
            state.readings += 1
            if state.renames {
                for index in state.events.indices where state.events[index].key.text.hasPrefix("made ") {
                    state.events[index].key = EventKey("synced " + state.events[index].key.text.dropFirst(5))
                }
            }
            return CalendarReading(of: state.events, calendars: state.calendars, from: from, to: to, also: also, hiding: hiding)
        }
    }

    /// It's told of its own changes, as the Mac's calendar is.
    public func write(_ change: CalendarChange) async -> CalendarAnswer {
        let (answer, listeners) = state.withLock { state in
            state.writes.append(change)
            guard state.access == .allowed, !state.refuses else { return (CalendarAnswer.refused, [AsyncStream<Void>.Continuation]()) }
            let answer = CalendarWriting.write(change, to: &state.events, of: state.calendars) {
                state.made += 1
                return EventKey("made \(state.made)")
            }
            return (answer, state.listeners)
        }
        for listener in listeners { listener.yield() }
        return answer
    }

    public var changes: AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { listener in state.withLock { $0.listeners.append(listener) } }
    }
}
