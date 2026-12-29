import Calendars
import Canvas
import CoreGraphics
import Foundation
import Scheduling
import TestKit

/// The cards a file has, brought to a reading at a time.
@MainActor
private final class Cards {
    var span = CalendarSpan(first: Week.monday, count: 7)
    var cards: [ShapeID: MeetingCard] = [:]
    var used: Set<ShapeID> = []
    var held: Set<ShapeID> = []

    @discardableResult
    func read(_ events: [CalendarEvent], calendars: [CalendarName] = [Week.work, Week.home], hidden: Set<String> = []) -> MeetingPlan {
        let plan = MeetingPlan.changes(cards: cards.map { .init(id: $0.key, props: $0.value, isUsed: used.contains($0.key), isHeld: held.contains($0.key)) }, span: span,
                                       reading: Week.reading(events, calendars: calendars, hidden: hidden), in: Week.zone)
        for id in plan.removed { cards[id] = nil }
        cards.merge(plan.changed) { $1 }
        cards.merge(plan.added) { $1 }
        return plan
    }
    subscript(_ title: String) -> MeetingCard? { cards.values.first { $0.name == title } }
    /// The cards by the day each is on, from the Monday.
    var days: [Int: ShapeID] { Dictionary(cards.map { ($0.value.when!.day - Week.monday, $0.key) }, uniquingKeysWith: { first, _ in first }) }
    func id(_ title: String) -> ShapeID? { cards.first { $0.value.name == title }?.key }
    var titles: [String] { cards.values.map(\.name).sorted() }
}

@MainActor private let standup = Week.event("Standup", Week.monday, "09:30-09:45")
@MainActor private let design = Week.event("Webhooks design", Week.monday, "14:00-15:00")

/// An offsite that takes whole days, from one to another of the week.
@MainActor private func offsite(_ from: Int, _ to: Int) -> CalendarEvent {
    CalendarEvent(key: EventKey("offsite"), calendar: Week.work, title: "Offsite", start: (Week.monday + from).start(in: Week.zone),
                  end: (Week.monday + to + 1).start(in: Week.zone), isAllDay: true)
}

@MainActor let planTests = Suite("What a reading changes", [
    test("Each meeting has a card at its hours, and the same reading again changes nothing") {
        let file = Cards()
        file.read([standup, design])
        expectEqual(file.titles, ["Standup", "Webhooks design"])
        expectEqual(file["Webhooks design"]?.frame, CGRect(x: 106, y: 14 * 78 + 1, width: 340, height: 76))
        expect(file.read([design, standup]).isEmpty)
    },
    test("A meeting the calendar moves is moved, and says when it was") {
        let file = Cards()
        file.read([design])
        let id = file.id("Webhooks design")
        let plan = file.read([Week.event("Webhooks design", Week.monday, "15:00-16:00")])
        expect(plan.moved.isEmpty && plan.added.isEmpty)
        expectEqual(file.id("Webhooks design"), id)
        expectEqual(file["Webhooks design"]?.was?.text, "2026-12-28 14:00-15:00")
        expectEqual(file["Webhooks design"]?.frame.minY, 15 * 78 + 1)
    },
    test("To another of the file's days it goes there, the same card") {
        let file = Cards()
        file.read([design])
        let plan = file.read([Week.event("Webhooks design", Week.monday + 2, "14:00-15:00")])
        expectEqual(plan.moved, [CalendarID.meeting(made: "webhooks design"): Week.monday + 2])
        expect(plan.removed.isEmpty && plan.added.isEmpty)
    },
    test("Out of the file's days, or off the calendar, a card with nothing on it goes") {
        let file = Cards()
        file.read([standup, design])
        file.read([Week.event("Webhooks design", Week.monday + 7, "14:00-15:00")])
        expectEqual(file.titles, [])
    },
    test("One with something on it stays and says what became of it, then comes back with its meeting") {
        let file = Cards()
        file.read([standup, design])
        file.used = Set(file.cards.keys)
        let before = file["Webhooks design"]?.frame
        file.read([Week.event("Webhooks design", Week.monday + 7, "14:00-15:00")])
        expectEqual(file["Webhooks design"]?.off, .moved(to: Week.monday + 7))
        expectEqual(file["Standup"]?.off, .cancelled)
        expectEqual(file["Webhooks design"]?.frame, before)
        file.read([standup, design])
        expect(file["Webhooks design"]?.off == nil && file["Standup"]?.off == nil)
        expect(file["Webhooks design"]?.was == nil, "it is when it was")
    },
    test("A calendar that isn't read says nothing of its meetings; one the person hid takes its unused ones away") {
        let file = Cards(), run = Week.event("Run", Week.monday, "07:00-08:00", calendar: Week.home), dinner = Week.event("Dinner", Week.monday, "19:00-20:00", calendar: Week.home)
        file.read([standup, run, dinner])
        expect(file.read([standup], calendars: [Week.work]).isEmpty)
        file.used = [file.id("Dinner")!]
        file.read([standup], hidden: ["h"])
        expectEqual(file.titles, ["Dinner", "Standup"])
        expect(file["Dinner"]?.off == nil)
    },
    test("A meeting whose name on its server changed is the one called the same, that day") {
        let file = Cards()
        file.read([standup, design])
        let id = file.id("Webhooks design")
        file.used = [id!]
        let plan = file.read([standup, Week.event("Webhooks design", Week.monday, "15:00-16:00", key: "new")])
        expect(plan.added.isEmpty && plan.removed.isEmpty)
        expectEqual(file.id("Webhooks design"), id)
        expectEqual(file["Webhooks design"]?.event, "new")
        expect(CalendarID.meeting(made: file["Webhooks design"]!.made) == id)
        expect(file.read([standup, Week.event("Webhooks design", Week.monday, "15:00-16:00", key: "new")]).isEmpty)
    },
    test("A meeting on two of the person's calendars has one card") {
        let file = Cards()
        file.read([design, Week.event("Webhooks design", Week.monday, "14:00-15:00", calendar: Week.home)])
        expectEqual(file.titles, ["Webhooks design"])
        expectEqual(file["Webhooks design"]?.calendar, "Home")
    },
    test("A meeting put where a cancelled one still is goes beside it") {
        let file = Cards()
        file.read([design])
        file.used = Set(file.cards.keys)
        file.read([Week.event("Retro", Week.monday, "14:00-15:00")])
        expect(file["Retro"]!.frame.intersects(file["Webhooks design"]!.frame) == false)
        // Once a person has moved it, it is no part of the day's.
        file.cards[file.id("Webhooks design")!]!.frame = CGRect(x: 600, y: 40, width: 200, height: 76)
        file.read([Week.event("Retro", Week.monday, "14:00-15:00")])
        expectEqual(file["Webhooks design"]?.frame.minX, 600)
        expectEqual(file["Retro"]?.frame.width, 340)
    },
    test("An event whose name went and came back never takes the card another has now") {
        let file = Cards()
        file.read([design])
        file.read([Week.event("Webhooks design", Week.monday, "14:00-15:00", key: "new")])
        let events = [Week.event("Webhooks design", Week.monday, "14:00-15:00", key: "new"), Week.event("Retro", Week.monday, "16:00-17:00", key: "webhooks design")]
        file.read(events)
        expectEqual(file.titles, ["Retro", "Webhooks design"])
        expect(file.read(events).isEmpty)
        expect(file.cards.allSatisfy { CalendarID.meeting(made: $0.value.made) == $0.key })
    },
    test("A card that can't be written is left as it is, is still its meeting's, and is among those a day lays out") {
        let file = Cards()
        file.read([design])
        let id = file.id("Webhooks design")!, before = file.cards[id]
        file.held = [id]
        expect(file.read([Week.event("Webhooks design", Week.monday, "15:00-16:00")]).isEmpty, "moved")
        expect(file.read([]).isEmpty, "gone, with nothing on it")
        let plan = file.read([design, Week.event("Retro", Week.monday, "14:00-15:00")])
        expectEqual(plan.added.count, 1)
        expectEqual(file.cards[id], before)
        expect(file["Retro"]!.frame.width < HourScale.lane, "a column of its own")
    },
    test("An event that shrank, then moved, takes the card it still had along, not the one it left cancelled") {
        // In whichever order the file has its cards.
        for _ in 0..<8 {
            let file = Cards()
            file.read([offsite(1, 2)])
            file.used = Set(file.cards.keys)
            let tuesday = file.days[1]!, wednesday = file.days[2]!
            file.read([offsite(2, 2)])
            expectEqual(file.cards[tuesday]?.off, .cancelled)
            file.read([offsite(3, 3)])
            expectEqual([file.cards[tuesday]?.when?.day, file.cards[wednesday]?.when?.day], [Week.monday + 1, Week.monday + 3])
            expectEqual([file.cards[tuesday]?.off, file.cards[wednesday]?.off], [.cancelled, nil])
            // To the day the cancelled one is on, too.
            file.read([offsite(1, 1)])
            expectEqual([file.cards[tuesday]?.when?.day, file.cards[wednesday]?.when?.day], [Week.monday + 1, Week.monday + 1])
            expectEqual([file.cards[tuesday]?.off, file.cards[wednesday]?.off], [.cancelled, nil])
        }
    },
    test("A day of an event over several keeps its card for as long as the event has that day") {
        let file = Cards()
        file.read([offsite(1, 2)])
        file.used = Set(file.cards.keys)
        let first = file.days
        let longer = file.read([offsite(0, 2)])
        expect(longer.moved.isEmpty && longer.removed.isEmpty, "\(longer.moved)")
        expectEqual(longer.added.values.compactMap(\.when?.day), [Week.monday])
        expect(file.days[1] == first[1] && file.days[2] == first[2])
        expect(file.read([offsite(0, 2)]).isEmpty)
        file.used = Set(file.cards.keys)
        let shorter = file.read([offsite(2, 2)])
        expect(shorter.moved.isEmpty && shorter.added.isEmpty && shorter.removed.isEmpty)
        expectEqual(file.days[2], first[2])
        expectEqual(file.days[1].flatMap { file.cards[$0]?.off }, .cancelled)
        expect(file.cards[first[2]!]?.off == nil)
    },
    test("An event over several days that moves altogether takes its cards with it, day for day") {
        let file = Cards()
        file.read([offsite(1, 2)])
        let first = file.days
        let plan = file.read([offsite(3, 4)])
        expectEqual(plan.moved, [first[1]!: Week.monday + 3, first[2]!: Week.monday + 4])
        expect(plan.added.isEmpty && plan.removed.isEmpty)
    },
    test("Hiding one of two calendars of a name leaves what's cancelled in the other to be marked so") {
        let other = CalendarName(id: "w2", title: "Work", color: "#FF9500")
        let file = Cards()
        file.read([design], calendars: [Week.work, other])
        file.used = Set(file.cards.keys)
        file.read([], calendars: [Week.work, other], hidden: ["w2"])
        expectEqual(file["Webhooks design"]?.off, .cancelled)
        let both = Cards()
        both.read([design], calendars: [Week.work, other])
        both.used = Set(both.cards.keys)
        expect(both.read([], calendars: [Week.work, other], hidden: ["w", "w2"]).isEmpty, "neither is read, so nothing is known")
    },
])
