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
            return CalendarReading(of: state.events, calendars: state.calendars, from: from, to: to, also: also, hiding: hiding)
        }
    }

    public var changes: AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { listener in state.withLock { $0.listeners.append(listener) } }
    }
}
