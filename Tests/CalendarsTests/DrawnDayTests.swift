import Adornments
import AppKit
import Calendars
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Geometry
import Scheduling
import TestKit
import Titles

// Days drawn on an ordinary board, as an agent draws them: each has its hours, and none has anything to do with the person's calendar.

@MainActor private let day = Week.monday

/// A day somebody drew.
@MainActor private func drawn(_ day: CivilDay, at frame: CGRect = CGRect(x: 40, y: 60, width: 176, height: 316)) -> AnyShapeRecord {
    AnyShapeRecord(ShapeRecord(id: ShapeID(), DayCard(frame: frame, day: day)))
}

/// An ordinary file with `shapes` on it, seen, and those on the days' boards.
@MainActor private func plain(_ world: CalendarWorld, _ shapes: [AnyShapeRecord], on boards: [ShapeID: [AnyShapeRecord]] = [:]) -> EditorHarness {
    world.open(CanvasFile(root: CanvasDocument(shapes: shapes), children: boards.mapValues { CanvasDocument(shapes: $0) }))
}

/// A plan at some times, where the hours have it.
@MainActor private func plan(_ times: String) -> AnyShapeRecord {
    let slot = Slot(times)!
    var record = AnyShapeRecord(ShapeRecord(id: ShapeID(), Parcel(Hours(origin: DayLayout.origin, shown: 8...18).frame(of: slot))))
    record[SlotProperty.self] = slot
    return record
}

@MainActor let drawnDayTests = Suite("A day drawn on any board", [
    test("it has its hours, which open with room round them, and what is put there takes a time; the board it's on has none") {
        let world = try CalendarWorld(), card = drawn(day), h = plain(world, [card]), own = BoardID(owner: card.id), calendar = h.editor.calendar!
        expectEqual(calendar.day(of: own), day)
        expect(!calendar.keeps(own), "it isn't the calendar's")
        expectEqual(calendar.day(of: .root), nil)
        expectEqual(h.editor.hours(on: .root), nil)
        expectEqual(h.editor.hours(on: own)?.shown, 8...18)
        let late = plan("19:00-20:30"), id = late.id
        h.editor.transact(on: own, "Plan") { $0.insert(late) }
        expectEqual(h.editor.frame(inFile: id)?.minY, Hours(origin: DayLayout.origin, shown: 8...21).frame(of: Slot("19:00-20:30")!).minY)
        expectEqual(h.editor.hours(on: own)?.shown, 8...21, "and the hours go on as far as it does")
        expect(h.enter(card.id))
        expect(h.editor.boardBounds.contains(CGRect(x: DayLayout.origin.x, y: 8 * HourScale.hour, width: HourScale.lane, height: 13 * HourScale.hour)), "\(h.editor.boardBounds)")
    },
    test("nothing asks for the person's calendar, or reads it, for a file with days drawn on it; and what's planned there can't be put on one") {
        let world = try CalendarWorld([Week.event("Standup", day, "09:30-10:00")]), block = plan("14:00-15:00"), card = drawn(day)
        let h = plain(world, [card], on: [card.id: [block]])
        h.editor.turn(CalendarKit.self, on: true)
        expect(h.enter(card.id))
        world.settle()
        expectEqual(world.source.readings, 0)
        expectEqual(h.editor.document.shapes.map(\.id), [block.id], "no meeting of theirs is on it")
        let calendar = h.editor.calendar!
        expectEqual(calendar.canPutOn([block.id]), [])
        calendar.putOn(Week.work, [block.id])
        world.settle()
        expectEqual(h.editor.file.record(block.id)?.onCalendar, nil)
        expectEqual(world.source.writes, [])
    },
    test("in a file that follows the calendar, a day drawn is still no day of the calendar's, and a block carried to it comes off the calendar") {
        let world = try CalendarWorld([Week.event("Standup", day, "09:30-10:00")]), h = world.open(world.file(days: 7)), card = drawn(day, at: CGRect(x: 2000, y: 0, width: 176, height: 316))
        h.editor.transact("Draw") { $0.insert(card) }
        world.settle()
        let own = BoardID(owner: card.id), calendar = h.editor.calendar!
        expect(calendar.keeps(BoardID(owner: CalendarID.day(day))))
        expect(!calendar.keeps(own))
        expect(h.editor.file[own].shapes.isEmpty, "the meeting is on the calendar's own Monday")
        let block = world.blockOnWork("Write the memo", "14:00-15:30", of: h)
        expectEqual(world.listed.count, 2)
        let monday = BoardID(owner: CalendarID.day(day))
        h.editor.transact(on: monday, "Move") { expect($0.move([block], from: monday, to: own)) }
        world.settle()
        expectEqual(world.says(block, in: h), "Write the memo 0 14:00-15:30", "it has its time there, and no calendar")
        expectEqual(world.listed.count, 1, "\(world.listed)")
    },
    test("the time now is on its board while it's today, and its pill says so from midnight, with nothing else going on") {
        let world = try CalendarWorld(now: Week.at(day, "23:00")), card = drawn(day + 1), h = plain(world, [card])
        @MainActor func tint() -> AdornmentTint? { h.pill(of: card.id)?.tint }
        expectEqual(h.editor.calendar!.drawnDays, [card.id: day + 1])
        expect(tint() == nil, "a day ahead")
        world.pass(2 * 3600)
        world.settle()
        expectEqual(h.editor.calendar!.today, day + 1)
        expect(tint() != nil, "today")
        expect(h.enter(card.id))
        world.pass(9 * 3600)
        h.editor.camera = Camera(origin: CGPoint(x: 0, y: 9.5 * HourScale.hour), zoom: 1)
        let minute = h.editor.calendar!.minute, rep = renderBitmap(h.editor, size: CGSize(width: 900, height: 700))
        expect((600...615).contains(minute), "\(minute)")
        let color = pixel(rep, at: h.editor.camera.toView(CGPoint(x: DayLayout.origin.x + HourScale.lane + 4, y: HourScale.height(ofMinutes: minute))))
        expect(color[0] > color[1] + 60 && color[0] > color[2] + 60, "the red line: \(color)")
    },
    test("drawn after midnight on a board left open since the day before, it's today") {
        let world = try CalendarWorld(now: Week.at(day, "23:00")), h = plain(world, []), card = drawn(day + 1)
        world.pass(2 * 3600)
        h.editor.transact("Draw") { $0.insert(card) }
        expectEqual(h.editor.calendar!.today, day + 1)
        expect(h.pill(of: card.id)?.tint != nil, "today")
    },
    test("drawn, changed, deleted and undone, the days of the file are followed on whichever board they are") {
        let world = try CalendarWorld(), first = drawn(day), h = plain(world, [first]), calendar = h.editor.calendar!, second = drawn(day + 1)
        h.editor.transact(on: BoardID(owner: first.id), "Draw") { $0.insert(second) }
        expectEqual(calendar.drawnDays, [first.id: day, second.id: day + 1])
        h.editor.transact("Change") { $0.update(first.id, as: DayCard.self) { $0.props.day = day + 5 } }
        expectEqual(calendar.drawnDays[first.id], day + 5)
        h.editor.transact("Delete") { $0.delete([first.id]) }
        expectEqual(calendar.drawnDays, [:], "with the day on its board")
        h.editor.undo()
        expectEqual(calendar.drawnDays, [first.id: day + 5, second.id: day + 1])
    },
    test("days level with one another show the same hours, so a time is at one height across them, and one that isn't shows its own") {
        let world = try CalendarWorld(), size = CGSize(width: 176, height: 316)
        let cards = [CGPoint(x: 40, y: 60), CGPoint(x: 240, y: 60), CGPoint(x: 440, y: 90)].enumerated().map { drawn(day + $0, at: CGRect(origin: $1, size: size)) }
        let h = plain(world, cards, on: [cards[0].id: [plan("10:00-12:00")], cards[1].id: [plan("10:00-12:00"), plan("20:00-23:00")], cards[2].id: [plan("10:00-12:00")]])
        /// How far down a card its first block begins.
        @MainActor func first(_ card: Int) throws -> CGFloat {
            let rep = renderBitmap(h.editor, size: CGSize(width: 900, height: 700)), frame = try h.frame(of: cards[card].id)
            func at(_ x: CGFloat, _ y: CGFloat) -> [Int] { pixel(rep, at: h.editor.camera.toView(CGPoint(x: x, y: y))) }
            let paper = at(frame.minX + 40, frame.minY + 16)
            return try require(stride(from: 20, to: frame.height - 8, by: 1).first { at(frame.minX + 40, frame.minY + $0) != paper })
        }
        h.editor.camera = Camera(origin: .zero, zoom: 1)
        expectEqual(try first(0), try first(1))
        expect(try first(2) > first(0) + 10, "its hours end at six")
        h.editor.transact("Level") { $0.update(cards[2].id) { $0.box?.origin.y = 60 } }
        expectEqual(try first(2), try first(0), "put level with them")
    },
    test("it can be moved, resized and deleted, and no key of a person's makes one with no date") {
        let world = try CalendarWorld(), card = drawn(day), h = plain(world, [card])
        h.editor.turn(CalendarKit.self, on: true)
        expect(!h.editor.isReadOnly(card.id))
        expect(h.editor.registry.placement(for: DayCard.kind) != nil)
        expect(h.editor.registry.placementByHand(for: DayCard.kind) == nil)
        expect(!h.editor.canInsertBeside([card.id]))
        h.editor.transact("Delete") { $0.delete([card.id]) }
        expectEqual(h.editor.document.shapes.count, 0)
    },
    test("VoiceOver hears what is planned on it, and nothing of meetings") {
        let world = try CalendarWorld(now: Week.at(day - 3, "08:00")), cards = [drawn(day), drawn(day + 1, at: CGRect(x: 400, y: 0, width: 176, height: 316))]
        let h = plain(world, cards, on: [cards[0].id: [plan("10:00-12:00"), plan("14:00-15:00")]])
        expectEqual(cards.map { h.editor.accessibleDescription(of: $0.id)?.label }, ["Mon 28 Dec, Day, 2 planned", "Tue 29 Dec, Day, nothing planned"])
    },
])
