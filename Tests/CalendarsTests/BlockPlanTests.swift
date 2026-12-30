import Calendars
import Canvas
import Foundation
import Scheduling
import TestKit

/// A file's blocks and a calendar, brought together a round at a time as the board's service and the hub do, with values alone.
@MainActor
final class BlockFile {
    var span = CalendarSpan(first: Week.monday, count: 3)
    var blocks: [ShapeID: BlockPlan.Block] = [:]
    var links: [BlockLink] = []
    var events: [CalendarEvent] = []
    var calendars = [Week.work, Week.home]
    var hidden: Set<String> = []
    var closed: Set<CivilDay> = []
    var refused: [ShapeID: CalendarChange] = [:]
    /// Events that are meetings in the file.
    var meetings: Set<EventKey> = []
    var zone = Week.zone
    /// The answers of a round don't come: the file closes before they do.
    var isDeaf = false
    private(set) var asked: [CalendarChange] = []
    private var made = 0

    @discardableResult
    func block(_ name: String?, _ times: String, day: Int = 0, on calendar: CalendarName = Week.work, isNamed: Bool = true, title: String? = nil) -> ShapeID {
        let id = ShapeID()
        blocks[id] = BlockPlan.Block(id: id, when: MeetingTime(day: Week.monday + day, slot: Slot(times)), name: name, isNamed: isNamed, title: title, on: OnCalendar(id, calendar))
        return id
    }

    /// One reading, and what it comes to: what the file has of it, and what the calendar is asked, answered at once.
    @discardableResult
    func round() -> BlockPlan {
        let plan = BlockPlan.changes(blocks: Array(blocks.values), links: links, reading: Week.reading(events, calendars: calendars, hidden: hidden), span: span, closed: closed,
                                     refused: refused, meetings: meetings, in: zone)
        blocks.merge(plan.changed) { $1 }
        for id in plan.off { blocks[id] = nil }
        links = plan.links
        for ask in plan.asks {
            asked.append(ask.change)
            let answer = answer(ask.change)
            guard !isDeaf else { continue }
            links.removeAll { $0.block == ask.block }
            switch answer {
            case .done(let key):
                if var link = ask.link {
                    link.event = key?.text
                    links.append(link)
                }
            default: if let link = plan.links.first(where: { $0.block == ask.block }) { links.append(link) }
            }
        }
        links.sort { $0.block.description < $1.block.description }
        return plan
    }

    /// Rounds till one changes nothing.
    func settle(file: StaticString = #fileID, line: UInt = #line) {
        for _ in 0..<6 {
            let before = (blocks, links, events)
            let plan = round()
            if plan.asks.isEmpty, before.0 == blocks, before.1 == links, before.2 == events { return }
        }
        expect(false, "it never settles", file: file, line: line)
    }

    private func answer(_ change: CalendarChange) -> CalendarAnswer {
        func home(_ words: EventWords) -> CalendarName? { calendars.first { $0.id == words.calendar && $0.isWritable } }
        func index(_ key: EventKey, _ words: EventWords) -> Int? { events.firstIndex { $0.key == key && EventWords($0) == words && !$0.hasGuests } }
        switch change {
        case .make(let words):
            guard let home = home(words) else { return .refused }
            made += 1
            events.append(CalendarEvent(key: EventKey("e\(made)"), calendar: home, title: words.title, start: words.start, end: words.end))
            return .done(EventKey("e\(made)"))
        case .change(let key, let from, let to):
            guard let index = index(key, from), let home = home(to) else { return .stale }
            (events[index].calendar, events[index].title, events[index].start, events[index].end) = (home, to.title, to.start, to.end)
            return .done(key)
        case .remove(let key, let from):
            guard let index = index(key, from) else { return .stale }
            events.remove(at: index)
            return .done(nil)
        }
    }

    /// The events as the calendar would list them.
    var listed: [String] { events.map(Week.listing).sorted() }
    func says(_ id: ShapeID) -> String? {
        blocks[id].map { "\($0.name ?? "-") \($0.on.name) \($0.when.day - Week.monday) \($0.when.slot?.text ?? "all day")" }
    }
    func move(_ id: ShapeID, _ times: String, day: Int = 0) { blocks[id]?.when = MeetingTime(day: Week.monday + day, slot: Slot(times)) }
    func rename(_ id: ShapeID, _ name: String?) {
        blocks[id]?.name = name
        blocks[id]?.title = name ?? "Untitled"
    }
    func edit(_ index: Int = 0, _ change: (inout CalendarEvent) -> Void) { change(&events[index]) }
}

@MainActor private func at(_ clock: String, day: Int = 0) -> Date { Week.at(Week.monday + day, clock) }

@MainActor let blockPlanTests = Suite("A block and its event", [
    test("One put on a calendar has one event there, at its hours, and the next reading changes nothing") {
        let file = BlockFile()
        let id = file.block("Write the memo", "14:00-15:30")
        file.settle()
        expectEqual(file.listed, ["Write the memo Work 0 14:00-15:30"])
        expectEqual(file.asked.count, 1)
        expectEqual(file.links.map(\.block), [id])
        expectEqual(file.links.first?.event, "e1")
        expectEqual(file.round().events, [EventKey("e1")], "its event is no meeting here")
        expectEqual(file.asked.count, 1)
    },
    test("What the person changes goes to the event: the time, the day, the name, the calendar") {
        let file = BlockFile()
        let id = file.block("Memo", "14:00-15:00")
        file.settle()
        file.move(id, "09:15-10:00", day: 2)
        file.settle()
        expectEqual(file.listed, ["Memo Work 2 09:15-10:00"])
        file.rename(id, "Write the memo")
        file.settle()
        expectEqual(file.listed, ["Write the memo Work 2 09:15-10:00"])
        file.blocks[id]?.on = OnCalendar(id, Week.home)
        file.settle()
        expectEqual(file.listed, ["Write the memo Home 2 09:15-10:00"])
        file.rename(id, nil)
        file.settle()
        expectEqual(file.listed, ["Untitled Home 2 09:15-10:00"])
        expectEqual(file.says(id), "- Home 2 09:15-10:00", "it has no name for that")
        expectEqual(file.asked.count, 5)
    },
    test("What the calendar changes comes to the block") {
        let file = BlockFile()
        let id = file.block("Memo", "14:00-15:00")
        file.settle()
        file.edit { ($0.start, $0.end) = (at("16:00", day: 1), at("16:45", day: 1)) }
        file.settle()
        expectEqual(file.says(id), "Memo Work 1 16:00-16:45")
        file.edit { $0.title = "Memo, second draft" }
        file.settle()
        expectEqual(file.says(id), "Memo, second draft Work 1 16:00-16:45")
        file.edit { $0.calendar = Week.home }
        file.settle()
        expectEqual(file.says(id), "Memo, second draft Home 1 16:00-16:45")
        file.edit { $0.title = "" }
        file.settle()
        expectEqual(file.says(id), "- Home 1 16:00-16:45")
        expectEqual(file.asked.count, 1, "nothing goes back")
    },
    test("Changed on both sides, each thing goes the way it was changed, and where both changed one the calendar has it") {
        let file = BlockFile()
        let id = file.block("Memo", "14:00-15:00")
        file.settle()
        file.rename(id, "Mine")
        file.edit { ($0.start, $0.end) = (at("10:00"), at("11:00")) }
        file.settle()
        expectEqual(file.says(id), "Mine Work 0 10:00-11:00")
        expectEqual(file.listed, ["Mine Work 0 10:00-11:00"])
        file.move(id, "12:00-13:00")
        file.edit { ($0.start, $0.end) = (at("17:00"), at("17:30")) }
        file.settle()
        expectEqual(file.says(id), "Mine Work 0 17:00-17:30")
        expectEqual(file.listed, ["Mine Work 0 17:00-17:30"])
    },
    test("Deleted, or taken off, the block's event goes; undone, it has one again; its event deleted, the block stays, off the calendar") {
        let file = BlockFile()
        let id = file.block("Memo", "14:00-15:00"), was = file.blocks[id]
        file.settle()
        file.blocks[id] = nil
        file.settle()
        expectEqual(file.listed, [])
        expectEqual(file.links, [])
        file.blocks[id] = was
        file.settle()
        expectEqual(file.listed, ["Memo Work 0 14:00-15:00"])
        file.events = []
        expectEqual(file.round().off, [id])
        expectEqual(file.links, [])
        file.settle()
        expectEqual(file.listed, [], "and isn't made again")
    },
    test("Made all day, over days, or on a day the file hasn't, the event is let go, and the block stays where it is") {
        for change in [{ $0.isAllDay = true }, { $0.end = at("15:00", day: 2) }, { ($0.start, $0.end) = (at("14:00", day: 9), at("15:00", day: 9)) }] as [(inout CalendarEvent) -> Void] {
            let file = BlockFile()
            let id = file.block("Memo", "14:00-15:00")
            file.settle()
            file.edit(0, change)
            let plan = file.round()
            expectEqual(plan.off, [id])
            expectEqual(plan.asks, [])
            expectEqual(plan.events, [], "a meeting from then on, where it is one")
            expectEqual(file.links, [])
            expectEqual(file.events.count, 1, "the event is left alone")
        }
    },
    test("An event others are asked to is never written to: the block follows it, and deleted leaves it there") {
        let file = BlockFile()
        let id = file.block("Memo", "14:00-15:00")
        file.settle()
        file.edit { $0.people = [EventPerson(name: "Sam Okafor", answer: .going)] }
        file.settle()
        expect(file.blocks[id]!.on.hasGuests)
        file.move(id, "09:00-10:00")
        file.rename(id, "Mine")
        file.settle()
        expectEqual(file.says(id), "Memo Work 0 14:00-15:00")
        file.edit { ($0.start, $0.end) = (at("15:00"), at("16:00")) }
        file.settle()
        expectEqual(file.says(id), "Memo Work 0 15:00-16:00")
        file.blocks[id] = nil
        file.settle()
        expectEqual(file.listed, ["Memo Work 0 15:00-16:00"])
        expectEqual(file.asked.count, 1)
    },
    test("A file that closed before it heard finds the event it made, by what it says, and never makes two") {
        let file = BlockFile()
        let id = file.block("Memo", "14:00-15:00")
        file.isDeaf = true
        file.round()
        expectEqual(file.links.map(\.event), [nil])
        expectEqual(file.listed.count, 1)
        file.isDeaf = false
        // Moved before it's opened to a calendar again, it's still that one.
        file.move(id, "16:00-17:00")
        file.settle()
        expectEqual(file.listed, ["Memo Work 0 16:00-17:00"])
        expectEqual(file.links.map(\.event), ["e1"])
    },
    test("An event the server gives another name is known by what it says") {
        let file = BlockFile()
        let id = file.block("Memo", "14:00-15:00")
        file.settle()
        file.events[0] = CalendarEvent(key: EventKey("server-7"), calendar: Week.work, title: "Memo", start: file.events[0].start, end: file.events[0].end)
        file.settle()
        expectEqual(file.links.map(\.event), ["server-7"])
        expectEqual(file.says(id), "Memo Work 0 14:00-15:00")
        expectEqual(file.asked.count, 1)
    },
    test("An event of the person's own that says what a block does is never taken for its event") {
        let file = BlockFile()
        file.events = [CalendarEvent(key: EventKey("theirs"), calendar: Week.work, title: "Lunch", start: at("12:00"), end: at("13:00"))]
        file.meetings = [EventKey("theirs")]
        let id = file.block("Lunch", "12:00-13:00")
        // The file closes before it hears of the one made.
        file.isDeaf = true
        file.round()
        file.isDeaf = false
        file.settle()
        expectEqual(file.links.map(\.event), ["e1"])
        expectEqual(file.listed.count, 2)
        file.events.removeAll { $0.key == EventKey("e1") }
        file.settle()
        expect(file.blocks[id] == nil, "off the calendar, as its event is gone")
        expectEqual(file.links, [])
        expectEqual(file.events.map(\.key), [EventKey("theirs")])
        expect(!file.asked.contains { if case .make = $0 { false } else { true } }, "nothing of theirs was touched")
    },
    test("Two blocks alike have an event each") {
        let file = BlockFile()
        let ids = [file.block("Memo", "14:00-15:00"), file.block("Memo", "14:00-15:00")]
        file.isDeaf = true
        file.round()
        file.isDeaf = false
        file.settle()
        expectEqual(file.listed.count, 2)
        expectEqual(Set(file.links.compactMap(\.event)).count, 2)
        file.blocks[ids[0]] = nil
        file.settle()
        expectEqual(file.listed.count, 1)
    },
    test("A calendar that's left out, or isn't on this Mac, says nothing of its events: nothing is made, taken off or forgotten") {
        let file = BlockFile()
        let id = file.block("Memo", "14:00-15:00")
        file.settle()
        let links = file.links, events = file.events
        file.hidden = [Week.work.id]
        file.events = []
        file.settle()
        expectEqual(file.links, links)
        expect(file.blocks[id] != nil)
        file.hidden = []
        file.calendars = [Week.home]
        file.settle()
        expectEqual(file.links, links)
        expect(file.blocks[id] != nil)
        file.calendars = [Week.work, Week.home]
        file.events = events
        file.settle()
        expectEqual(file.links, links)
        expectEqual(file.asked.count, 1)
    },
    test("On another Mac, where the calendar has another id, it's the one called that") {
        let file = BlockFile()
        let id = file.block("Memo", "14:00-15:00")
        file.settle()
        let there = CalendarName(id: "other-mac", title: "Work", color: "#1BADF8")
        file.calendars = [there, Week.home]
        file.edit { $0.calendar = there }
        file.move(id, "10:00-11:00")
        file.settle()
        expectEqual(file.listed, ["Memo Work 0 10:00-11:00"])
        expectEqual(file.events.count, 1)
    },
    test("A calendar that takes nothing isn't asked, and one that wouldn't take a block isn't asked twice") {
        let file = BlockFile()
        file.calendars = [CalendarName(id: "w", title: "Work", color: "#1BADF8", isWritable: false)]
        let id = file.block("Memo", "14:00-15:00")
        expectEqual(file.round().off, [id])
        expectEqual(file.asked, [])
        file.calendars = [Week.work]
        let again = file.block("Memo", "14:00-15:00")
        file.refused = [again: .make(EventWords(calendar: "w", title: "Memo", start: at("14:00"), end: at("15:00")))]
        expectEqual(file.round().off, [again])
        expectEqual(file.asked, [])
    },
    test("A locked block, and one coming to a locked day, wait as they are") {
        let file = BlockFile()
        let id = file.block("Memo", "14:00-15:00")
        file.settle()
        let links = file.links
        file.blocks[id]?.isHeld = true
        file.edit { ($0.start, $0.end) = (at("10:00"), at("11:00")) }
        file.settle()
        expectEqual(file.says(id), "Memo Work 0 14:00-15:00")
        file.blocks[id]?.isHeld = false
        file.closed = [Week.monday + 1]
        file.edit { ($0.start, $0.end) = (at("10:00", day: 1), at("11:00", day: 1)) }
        file.settle()
        expectEqual(file.says(id), "Memo Work 0 14:00-15:00")
        expectEqual(file.links, links)
        file.closed = []
        file.settle()
        expectEqual(file.says(id), "Memo Work 1 10:00-11:00")
        expectEqual(file.asked.count, 1)
    },
    test("A pull request's event is named once, as it's made, and only its time goes on") {
        let file = BlockFile()
        let id = file.block(nil, "14:00-15:00", isNamed: false, title: "Retry webhooks")
        file.settle()
        expectEqual(file.listed, ["Retry webhooks Work 0 14:00-15:00"])
        file.blocks[id]?.title = "Retry webhooks with backoff"
        file.move(id, "15:00-16:00")
        file.settle()
        expectEqual(file.listed, ["Retry webhooks Work 0 15:00-16:00"])
        file.edit { $0.title = "Review with Sam" }
        file.settle()
        expectEqual(file.listed, ["Review with Sam Work 0 15:00-16:00"])
        expectEqual(file.asked.count, 2)
    },
    test("A name waits while it's typed, and the time doesn't") {
        let file = BlockFile()
        let id = file.block("Memo", "14:00-15:00")
        file.settle()
        file.rename(id, "Memo for S")
        file.blocks[id]?.isBeingNamed = true
        file.move(id, "15:00-16:00")
        file.settle()
        expectEqual(file.listed, ["Memo Work 0 15:00-16:00"])
        file.rename(id, "Memo for Sam")
        file.blocks[id]?.isBeingNamed = false
        file.settle()
        expectEqual(file.listed, ["Memo for Sam Work 0 15:00-16:00"])
    },
    test("In another time zone the block moves with its event, and moved there it goes to that hour there") {
        let file = BlockFile()
        let id = file.block("Memo", "14:00-15:00")
        file.settle()
        var west = Calendar(identifier: .gregorian)
        west.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        file.zone = west
        file.settle()
        expectEqual(file.says(id), "Memo Work 0 11:00-12:00")
        expectEqual(file.asked.count, 1)
        file.move(id, "13:00-14:00")
        file.settle()
        expectEqual(file.listed, ["Memo Work 0 16:00-17:00"], "in New York")
    },
    test("To the end of a day, and over an hour a clock change leaves out") {
        let file = BlockFile()
        let late = file.block("Late", "23:00-24:00")
        file.settle()
        expectEqual(file.listed, ["Late Work 0 23:00-24:00"])
        expectEqual(file.says(late), "Late Work 0 23:00-24:00")
        // 14 March 2027: 02:00 is 03:00 in New York.
        let spring = BlockFile(), day = CivilDay("2027-03-14")!
        spring.span = CalendarSpan(first: day, count: 1)
        let id = ShapeID()
        spring.blocks[id] = BlockPlan.Block(id: id, when: MeetingTime(day: day, slot: Slot("02:00-02:30")), name: "Early", on: OnCalendar(id, Week.work))
        spring.settle()
        expectEqual(spring.events.count, 1)
        expectEqual(spring.asked.count, 1)
        expectEqual(spring.events[0].end.timeIntervalSince(spring.events[0].start), 1800)
    },
])

/// The same numbers each run.
struct Dice {
    private var state: UInt64
    init(_ seed: Int) { state = UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func roll(_ sides: Int) -> Int {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Int(state % UInt64(sides))
    }
    mutating func pick<T>(_ items: [T]) -> T? { items.isEmpty ? nil : items[roll(items.count)] }
    /// Of a day's quarter hours.
    mutating func slot() -> Slot {
        let start = roll(80) * 15
        return Slot(start: start, end: start + 15 + roll(8) * 15)
    }
}

@MainActor let blockPlanRandomTests = Suite("Blocks and events changed at random from both sides", [
    test("Whoever changes what, undone or not, heard of or not, each block ends with one event that says what it does") {
        for seed in 1...150 {
            var dice = Dice(seed)
            let file = BlockFile()
            var undo: [(ShapeID, BlockPlan.Block?)] = []
            /// What the person does to a block, and how it was before.
            @MainActor func change(_ id: ShapeID, _ body: (inout BlockPlan.Block?) -> Void) {
                undo.append((id, file.blocks[id]))
                body(&file.blocks[id])
            }
            for step in 0..<30 {
                let ids = file.blocks.keys.sorted { $0.description < $1.description }
                // What isn't heard of is a file closing: nobody else is at the calendar till it's opened.
                file.isDeaf = dice.roll(6) == 0
                switch dice.roll(file.isDeaf ? 6 : 10) {
                case 0: undo.append((file.block("Block \(step)", dice.slot().text, day: dice.roll(3), on: dice.pick(file.calendars)!), nil))
                case 1: if let id = dice.pick(ids) { change(id) { $0 = nil } }
                case 2: if let id = dice.pick(ids) { change(id) { $0?.when = MeetingTime(day: Week.monday + dice.roll(3), slot: dice.slot()) } }
                case 3: if let id = dice.pick(ids) { let name = "Renamed \(step)"; change(id) { $0?.name = name; $0?.title = name } }
                case 4: if let id = dice.pick(ids) { change(id) { $0?.on = OnCalendar(id, dice.pick(file.calendars)!) } }
                case 5: if let (id, was) = undo.popLast() { file.blocks[id] = was }
                case 6: if !file.events.isEmpty { file.events.remove(at: dice.roll(file.events.count)) }
                case 7:
                    if !file.events.isEmpty {
                        let slot = dice.slot(), day = Week.monday + dice.roll(3), index = dice.roll(file.events.count)
                        file.edit(index) { event in
                            event.start = day.start(in: Week.zone).addingTimeInterval(Double(slot.start) * 60)
                            event.end = event.start.addingTimeInterval(Double(slot.minutes) * 60)
                        }
                    }
                case 8: if !file.events.isEmpty { file.edit(dice.roll(file.events.count)) { $0.title = "Theirs \(step)" } }
                default: if !file.events.isEmpty { file.edit(dice.roll(file.events.count)) { $0.calendar = $0.calendar == Week.work ? Week.home : Week.work } }
                }
                // Some of it at once, some of it together with what comes next.
                if file.isDeaf || dice.roll(3) > 0 { file.round() }
                if file.isDeaf {
                    file.isDeaf = false
                    file.settle()
                }
                expect(file.events.count <= file.blocks.count + file.links.count, "\(seed), \(step): an event nobody has")
            }
            file.settle()
            let blocks = file.blocks.values.map { "\($0.name ?? "Untitled") \($0.on.name) \($0.when.day - Week.monday) \($0.when.slot!.text)" }.sorted()
            expectEqual(file.listed, blocks, "seed \(seed)")
            expectEqual(Set(file.links.compactMap(\.event)), Set(file.events.map(\.key.text)), "seed \(seed)")
        }
    },
])
