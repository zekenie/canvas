import Canvas
import CoreGraphics
import Foundation
import Scheduling

/// What brings a file's meetings to what the calendar says: which cards come, change, change days or go. Worked out from values alone
/// (`changes`), so one reading twice changes nothing the second time; the board's service (`CalendarBoard`) makes the changes.
public struct MeetingPlan: Equatable, Sendable {
    /// A meeting's card as the file has it.
    public struct Card: Equatable, Sendable {
        public var id: ShapeID
        public var props: MeetingCard
        /// Whether something of a person's is on it, or leads to it, or would come back to it with an undo: it stays, whatever the
        /// calendar does with its meeting.
        public var isUsed: Bool
        /// Whether nothing can write it: it's locked, or in or on something that is. It stays just as the file has it.
        public var isHeld: Bool

        public init(id: ShapeID, props: MeetingCard, isUsed: Bool, isHeld: Bool = false) {
            self.id = id
            self.props = props
            self.isUsed = isUsed
            self.isHeld = isHeld
        }
    }

    /// Cards to make, each on the board of the day it's on (`props.when`).
    public var added: [ShapeID: MeetingCard] = [:]
    /// Cards to write, on the board they are on once `moved` are.
    public var changed: [ShapeID: MeetingCard] = [:]
    /// Cards to take to another day's board, with their own.
    public var moved: [ShapeID: CivilDay] = [:]
    public var removed: Set<ShapeID> = []

    public var isEmpty: Bool { added.isEmpty && changed.isEmpty && moved.isEmpty && removed.isEmpty }

    /// `cards`: the file's meetings that are the calendar's (`CalendarID.meeting(made:)`), those off it too. `slots`: what else has a time, by
    /// day. `calendar`: the time zone.
    public static func changes(cards: [Card], span: CalendarSpan, reading: CalendarReading, slots: [CivilDay: [Slot]] = [:], in calendar: Calendar) -> MeetingPlan {
        // One a key, the first by calendar, for a meeting on two of the person's calendars.
        var pieces: [String: EventPiece] = [:], order: [String] = [], onDay: [CivilDay: [EventKey: String]] = [:]
        for event in reading.events.sorted(by: before) {
            for piece in EventPiece.pieces(of: event, in: calendar) where pieces[piece.key] == nil {
                pieces[piece.key] = piece
                order.append(piece.key)
                onDay[piece.when.day, default: [:]][event.key] = piece.key
            }
        }
        // The times a card has are by the time zone it was written in: here they are these.
        func here(_ time: MeetingTime?, of card: Card) -> MeetingTime? { time?.carried(from: calendar.inZone(card.props.zone), to: calendar) }
        // Those the calendar has come first throughout, so one off it takes back its meeting only where no other card is that meeting's.
        let cards = cards.sorted { ($0.props.off == nil ? 0 : 1, $0.props.made) < ($1.props.off == nil ? 0 : 1, $1.props.made) }
        var found: [ShapeID: EventPiece] = [:], taken: Set<String> = []
        func pair(_ card: Card, with key: String?) {
            guard found[card.id] == nil, let key, let piece = pieces[key], taken.insert(key).inserted else { return }
            found[card.id] = piece
        }
        for some in [cards.filter { $0.props.off == nil }, cards.filter { $0.props.off != nil }] {
            // A day of an event over several is that day's card for as long as the event has the day, however many come before it.
            for card in some {
                guard let day = here(card.props.when, of: card)?.day else { continue }
                pair(card, with: EventPiece.events(ofKey: card.props.event).lazy.compactMap { onDay[day]?[$0] }.first)
            }
            for card in some { pair(card, with: card.props.event) }
        }
        // An event whose name on its server changed (an invitation answered, a calendar moved to another account) is the one of its calendar
        // called the same, at the same time, or else that day.
        for sameTime in [true, false] {
            for card in cards where found[card.id] == nil {
                guard let when = here(card.props.when, of: card), let key = order.first(where: { key in
                    let piece = pieces[key]!
                    return !taken.contains(key) && piece.event.title == card.props.name && piece.event.calendar.title == card.props.calendar
                        && (sameTime ? piece.when == when : piece.when.day == when.day && piece.when.isAllDay == when.isAllDay)
                }) else { continue }
                pair(card, with: key)
            }
        }

        var plan = MeetingPlan(), after: [ShapeID: MeetingCard] = [:]
        // A card has its calendar's title alone, so a title is left out only where every calendar called that is.
        let known = Set(reading.calendars.map(\.title))
        let hidden = known.subtracting(reading.calendars.filter { !reading.hidden.contains($0.id) }.map(\.title))
        for card in cards {
            if card.isHeld {
                after[card.id] = card.props
                continue
            }
            var props = card.props
            (props.when, props.was) = (here(props.when, of: card), here(props.was, of: card))
            if props.zone != nil { props.zone = calendar.timeZone.identifier }
            if let piece = found[card.id], span.contains(piece.when.day) {
                // Whether the meeting itself moved is asked in the zone its card was written in, where one cut off at midnight is as it was.
                if let when = card.props.when, when != piece.when(in: calendar.inZone(card.props.zone)) { props.was = props.was == piece.when ? nil : props.when }
                if props.off != nil { props.was = nil }
                (props.off, props.when, props.zone, props.event) = (nil, piece.when, piece.zone(in: calendar, was: props.was), piece.key)
                (props.name, props.calendar, props.calendarColor) = (piece.event.title, piece.event.calendar.title, piece.event.calendar.color)
            } else if found[card.id] == nil, !known.contains(props.calendar) || hidden.contains(props.calendar) && card.isUsed {
                // Its calendar isn't read now, so nothing is known of it.
            } else if card.isUsed {
                props.off = found[card.id].map { .moved(to: $0.when.day) } ?? .cancelled
            } else {
                plan.removed.insert(card.id)
                continue
            }
            after[card.id] = props
        }
        for key in order where !taken.contains(key) {
            let piece = pieces[key]!
            guard span.contains(piece.when.day) else { continue }
            // A card that was made of this event and is another's now (its name changed, and came back) keeps its id.
            var made = key, id = CalendarID.meeting(made: made)
            while after[id] != nil || plan.removed.contains(id) {
                made += "'"
                id = CalendarID.meeting(made: made)
            }
            after[id] = MeetingCard(name: piece.event.title, when: piece.when, zone: piece.zone(in: calendar), calendar: piece.event.calendar.title,
                                    calendarColor: piece.event.calendar.color, event: key, made: made)
            plan.added[id] = after[id]
        }

        // Where each is on its day, those off the calendar among them that nobody has moved, so nothing lies over one.
        let had = Dictionary(cards.map { ($0.id, $0.props) }, uniquingKeysWith: { first, _ in first }), held = Set(cards.lazy.filter(\.isHeld).map(\.id))
        func isLaidOut(_ id: ShapeID) -> Bool {
            guard after[id]!.off != nil, let old = had[id] else { return true }
            return DayLayout.isInPlace(old) && old.when?.day == after[id]!.when?.day
        }
        for (day, ids) in Dictionary(grouping: after.keys.filter(isLaidOut), by: { after[$0]!.when?.day }) {
            guard let day else { continue }
            let ids = ids.sorted { a, b in
                let one = after[a]!, other = after[b]!
                return (one.name, one.made) < (other.name, other.made)
            }
            for (id, frame) in zip(ids, DayLayout.frames(of: ids.map { after[$0]!.when! }, with: slots[day] ?? [])) where !held.contains(id) { after[id]!.frame = frame }
        }
        for card in cards {
            guard let props = after[card.id], props != card.props else { continue }
            plan.changed[card.id] = props
            if props.off == nil, let day = props.when?.day, day != card.props.when?.day { plan.moved[card.id] = day }
        }
        for id in plan.added.keys { plan.added[id] = after[id] }
        return plan
    }

    /// The order events are told apart in, which nothing on screen shows but which of two alike comes first.
    static func before(_ a: CalendarEvent, _ b: CalendarEvent) -> Bool {
        (a.calendar.isSubscribed ? 1 : 0, a.calendar.title, a.start, a.key.text) < (b.calendar.isSubscribed ? 1 : 0, b.calendar.title, b.start, b.key.text)
    }
}
