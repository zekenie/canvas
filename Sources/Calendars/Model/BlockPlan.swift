import Canvas
import Foundation
import Scheduling

/// What brings a file's blocks and their events on the calendar together: what the calendar changed is written to the block, what the
/// person changed to the event, and where both changed one thing the calendar has it. Worked out from values alone (`changes`), as
/// `MeetingPlan` is; the board's service (`CalendarBoard`) writes the blocks, and the hub the calendar.
public struct BlockPlan: Equatable, Sendable {
    /// A block that is on a calendar, as the file has it.
    public struct Block: Equatable, Sendable {
        public var id: ShapeID
        /// Its day and its slot.
        public var when: MeetingTime
        /// What it's called; nil for none.
        public var name: String?
        /// Whether its name is the person's to give, and goes both ways. Else its event is called `title` as it's made, and never again.
        public var isNamed: Bool
        /// What an event of it is called.
        public var title: String
        public var on: OnCalendar
        /// Whether nothing can write it: it's locked, or in or on something that is.
        public var isHeld: Bool
        /// Its name is being typed.
        public var isBeingNamed: Bool

        public init(id: ShapeID, when: MeetingTime, name: String?, isNamed: Bool = true, title: String? = nil, on: OnCalendar, isHeld: Bool = false, isBeingNamed: Bool = false) {
            (self.id, self.when, self.name, self.isNamed, self.on) = (id, when, name, isNamed, on)
            (self.title, self.isHeld, self.isBeingNamed) = (title ?? name ?? BlockPlan.unnamed, isHeld, isBeingNamed)
        }
    }

    /// Something for the calendar.
    public struct Ask: Equatable, Sendable {
        public var block: ShapeID
        public var change: CalendarChange
        /// What the file is to remember once that's done; nil once there's no event.
        public var link: BlockLink?
    }

    /// Blocks to write, each to the day it's on by then.
    public var changed: [ShapeID: Block] = [:]
    /// Blocks that aren't on a calendar any more: what became of their events is no slot of the file's, or the event is gone.
    public var off: Set<ShapeID> = []
    /// What the file is to remember, in the order of the blocks' ids.
    public var links: [BlockLink] = []
    public var asks: [Ask] = []
    /// The events that are blocks here, and so no meetings.
    public var events: Set<EventKey> = []

    /// What an event of a block with no name is called.
    static let unnamed = "Untitled"

    /// `blocks`: those on a calendar, on the days of the file. `closed`: days nothing can be put on, as they're locked. `refused`: what a
    /// calendar wouldn't do, which isn't asked again. `meetings`: events that are meetings here already, so nobody's block: one that says just
    /// what a block does is never taken for the event made for it. `calendar`: the time zone.
    public static func changes(blocks: [Block], links: [BlockLink], reading: CalendarReading, span: CalendarSpan, closed: Set<CivilDay> = [],
                               refused: [ShapeID: CalendarChange] = [:], meetings: Set<EventKey> = [], in calendar: Calendar) -> BlockPlan {
        var plan = BlockPlan()
        let blocks = Dictionary(blocks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }), here = calendar.timeZone.identifier
        // Another Mac has other names for the same calendars: there it's the only one called that.
        func named(_ id: String, _ title: String) -> CalendarName? {
            if let same = reading.calendars.first(where: { $0.id == id }) { return same }
            let alike = reading.calendars.filter { $0.title == title }
            return alike.count == 1 ? alike[0] : nil
        }
        func home(of link: BlockLink) -> CalendarName? { named(link.calendar, link.calendarName) }
        func home(of on: OnCalendar) -> CalendarName? { named(on.calendar, on.name) }

        // Each by its event's name on the server, or, for one that has another now, or whose making was never heard of, by all it said.
        var found: [ShapeID: CalendarEvent] = [:], taken: Set<EventKey> = []
        let byKey = Dictionary(grouping: reading.events, by: \.key)
        for link in links {
            guard let key = link.event.map(EventKey.init), !taken.contains(key), let events = byKey[key] else { continue }
            found[link.block] = events.first { $0.calendar.id == home(of: link)?.id } ?? events[0]
            taken.insert(key)
        }
        for link in links where found[link.block] == nil {
            let homes = [home(of: link)?.id, blocks[link.block].flatMap { home(of: $0.on)?.id }]
            guard let event = reading.events.first(where: { event in
                !taken.contains(event.key) && !meetings.contains(event.key) && !event.isAllDay && homes.contains(event.calendar.id) && event.title == link.title
                    && EventWords(event).start == link.start && EventWords(event).end == link.end
            }) else { continue }
            found[link.block] = event
            taken.insert(event.key)
        }

        /// Puts a block on its calendar: remembered before the calendar is asked, so a file closed in between knows it when it sees it.
        func put(_ block: Block) {
            guard let home = home(of: block.on) else { return }
            let (start, end) = EventPiece.moments(of: block.when, in: calendar)
            let change = CalendarChange.make(EventWords(calendar: home.id, title: block.title, start: start, end: end))
            guard home.isWritable, refused[block.id] != change else { return _ = plan.off.insert(block.id) }
            let link = BlockLink(block: block.id, event: nil, calendar: block.on.calendar, calendarName: block.on.name, name: block.isNamed ? block.name : nil, when: block.when,
                                 zone: here, title: block.title, start: start, end: end)
            plan.links.append(link)
            plan.asks.append(Ask(block: block.id, change: change, link: link))
        }

        for link in links {
            let isKnown = home(of: link).map { !reading.hidden.contains($0.id) } ?? false
            guard let block = blocks[link.block] else {
                // Deleted, off the hours, or taken off by hand. One with guests is a meeting from then on, as calling it off would write to them.
                guard let event = found[link.block] else {
                    if link.event != nil, !isKnown { plan.links.append(link) }
                    continue
                }
                let change = CalendarChange.remove(event.key, from: EventWords(event))
                guard !event.hasGuests, refused[link.block] != change else { continue }
                plan.events.insert(event.key)
                plan.links.append(link)
                plan.asks.append(Ask(block: link.block, change: change, link: nil))
                continue
            }
            guard let event = found[link.block] else {
                if link.event == nil, isKnown, home(of: block.on) != nil {
                    put(block)
                } else if link.event != nil, isKnown, !block.isHeld {
                    plan.off.insert(block.id)
                } else {
                    plan.links.append(link)
                }
                continue
            }
            if let link = plan.bring(block, to: event, link, home: home(of: link), wanted: home(of: block.on), span: span, closed: closed, refused: refused[block.id], in: calendar) {
                plan.events.insert(event.key)
                plan.links.append(link)
            }
        }
        let linked = Set(links.map(\.block))
        for block in blocks.values.sorted(by: { $0.id.description < $1.id.description }) where !linked.contains(block.id) { put(block) }
        plan.links.sort { $0.block.description < $1.block.description }
        return plan
    }

    /// A block and its event, each brought to what the other changed. Nil once the event is no slot of the file's: the block stays where it
    /// is, and comes off the calendar.
    private mutating func bring(_ block: Block, to event: CalendarEvent, _ link: BlockLink, home: CalendarName?, wanted: CalendarName?, span: CalendarSpan,
                                closed: Set<CivilDay>, refused: CalendarChange?, in calendar: Calendar) -> BlockLink? {
        let says = EventWords(event), here = calendar.timeZone.identifier
        let isSlot = !event.isAllDay && says.end.timeIntervalSince(says.start) < 24 * 3600
        let time = EventPiece.time(from: says.start, to: says.end, in: calendar)
        guard isSlot, span.contains(time.day) else {
            guard !block.isHeld else { return link }
            off.insert(block.id)
            return nil
        }
        var new = block, next = link, to = says
        next.event = event.key.text

        if event.calendar.id != home?.id {
            new.on = OnCalendar(block.id, event.calendar)
            (next.calendar, next.calendarName) = (event.calendar.id, event.calendar.title)
        } else if let wanted, wanted.id != event.calendar.id {
            if wanted.isWritable, !event.hasGuests { to.calendar = wanted.id } else { new.on = OnCalendar(block.id, event.calendar) }
        } else {
            (new.on.name, new.on.color) = (event.calendar.title, event.calendar.color)
        }
        new.on.hasGuests = event.hasGuests

        // By what each said, not by the moment: an hour a clock change has twice, or not at all, comes back as another than it went.
        let hasMoved = says.start != link.start || says.end != link.end, wasMoved = block.when != link.when && !event.hasGuests
        if hasMoved || !wasMoved {
            if hasMoved || link.zone != here || block.when != link.when { new.when = time }
            (next.when, next.zone, next.start, next.end) = (new.when, here, says.start, says.end)
        } else {
            (to.start, to.end) = EventPiece.moments(of: block.when, in: calendar.inZone(link.zone))
        }
        if says.title != link.title || (event.hasGuests && block.isNamed && block.name != link.name) {
            next.title = says.title
            if block.isNamed {
                new.name = says.title.isEmpty || (says.title == link.title && link.name == nil) ? nil : says.title
                new.title = new.name ?? BlockPlan.unnamed
                next.name = new.name
            }
        } else if block.isNamed, block.name != link.name, !block.isBeingNamed {
            to.title = block.title
        }

        guard new == block || !block.isHeld && (new.when.day == block.when.day || !closed.contains(new.when.day)) else { return link }
        if new != block { changed[block.id] = new }
        let change = CalendarChange.change(event.key, from: says, to: to)
        if to != says, change != refused {
            var done = next
            if to.calendar != says.calendar { (done.calendar, done.calendarName) = (block.on.calendar, block.on.name) }
            (done.when, done.title, done.start, done.end) = (new.when, to.title, to.start, to.end)
            if to.title != says.title { done.name = block.name }
            asks.append(Ask(block: block.id, change: change, link: done))
        }
        return next
    }
}

extension EventPiece {
    /// When a slot of a day begins and ends, by `calendar`'s time zone: `time(from:to:in:)` the other way. A time of day a clock change
    /// leaves out is the first there is after it.
    static func moments(of when: MeetingTime, in calendar: Calendar) -> (start: Date, end: Date) {
        let slot = when.slot ?? Slot(start: 0, end: Slot.day), day = CivilDay.gregorian(calendar)
        func moment(_ minute: Int) -> Date {
            guard minute < Slot.day else { return (when.day + 1).start(in: calendar) }
            let midnight = when.day.start(in: calendar)
            return day.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: midnight) ?? midnight
        }
        let start = moment(slot.start), end = moment(slot.end)
        return (start, end > start ? end : start.addingTimeInterval(TimeInterval(slot.minutes * 60)))
    }
}
