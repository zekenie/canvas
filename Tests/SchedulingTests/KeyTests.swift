import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import DetailPanel
import Scheduling
import Selection
import SlashCommands
import TestKit

private let left = "\u{F702}", right = "\u{F703}", up = "\u{F700}", down = "\u{F701}"

@MainActor let keyTests = Suite("A time by keys", [
    test("Up and down move it a quarter hour, an hour with ⇧, one step a hold") {
        let desk = try Desk()
        let chip = desk.scheduled("14:00")
        desk.editor.selection = chip
        expect(desk.h.key(down))
        for _ in 0..<2 { expect(desk.h.key(down, isRepeat: true)) }
        expectEqual(desk.slot(chip), "14:45-15:45")
        expectEqual(desk.frame(chip).minY, top(14.75))
        desk.h.hold(.shift)
        desk.h.key(up)
        desk.h.hold([])
        expectEqual(desk.slot(chip), "13:45-14:45")
        desk.editor.undo()
        expectEqual(desk.slot(chip), "14:45-15:45")
        desk.editor.undo()
        expectEqual(desk.slot(chip), "14:00-15:00", "the held key's three, one step")
        desk.editor.redo()
        expectEqual(desk.slot(chip), "14:45-15:45")
    },
    test("Left and right take it off the hours, clear of everything at its time") {
        let desk = try Desk()
        let chip = desk.scheduled("10:15")
        desk.editor.selection = chip
        desk.h.key(right)
        expect(desk.slot(chip) == nil)
        expect(desk.frame(chip).minX > 440, "right of the meeting")
        expectEqual(desk.frame(chip).size, Chip.size)
        expectEqual(desk.frame(chip).minY, top(10.25))
        desk.editor.undo()
        expectEqual(desk.slot(chip), "10:15-11:15")
        desk.h.key(left)
        expect(desk.slot(chip) == nil)
        expect(desk.frame(chip).maxX < 100, "left of the hours")
    },
    test("⌥ and up or down shortens or lengthens it, as its handles do") {
        let desk = try Desk()
        let chip = desk.scheduled("14:00")
        desk.editor.selection = chip
        desk.h.hold(.option)
        desk.h.key(down)
        expectEqual(desk.slot(chip), "14:00-15:15")
        expectEqual(desk.frame(chip).height, 95.5)
        desk.h.key(up)
        desk.h.key(up)
        expectEqual(desk.slot(chip), "14:00-14:45")
        desk.h.key(left)
        expectEqual(desk.slot(chip), "14:00-14:45", "its width is the lane's")
        expectEqual(desk.editor.undoHistory.undoName, "Resize")
    },
    test("A shape with no time is nudged as any other, and one with it among them moves by the quarter") {
        let desk = try Desk()
        let chip = desk.scheduled("14:00"), free = desk.chip()
        desk.editor.selectedShapeIDs = [chip, free]
        desk.h.key(down)
        expectEqual(desk.slot(chip), "14:15-15:15")
        expectEqual(desk.origin(free), CGPoint(x: 600, y: 701))
    },
    test("The bar's /schedule gives a time, by itself or with an end, to what's picked out on a board with hours") {
        let desk = try Desk()
        let chip = desk.chip(), other = desk.chip(at: CGPoint(x: 600, y: 900))
        let commands = try require(desk.editor.slashCommands)
        let names = commands.commands(for: .selection([chip])).map(\.name)
        expect(names.contains("schedule") && !names.contains("unschedule"), "\(names)")
        expect(desk.editor.scheduling(run: "schedule", "14:30-15:30", on: [chip, other]))
        expectEqual(desk.slot(chip), "14:30-15:30")
        expectEqual(desk.slot(other), "14:30-15:30")
        expectEqual(desk.origin(chip)?.x, 100)
        expectEqual(desk.origin(other)?.x, 446)
        expectEqual(desk.editor.undoHistory.undoName, "Schedule")
        expect(!desk.editor.scheduling(run: "schedule", "soon", on: [chip]))
        expect(!desk.editor.scheduling(run: "schedule", "", on: [chip]))
        desk.editor.undo()
        expect(desk.slot(chip) == nil)
        expectEqual(desk.origin(chip), CGPoint(x: 600, y: 700))
    },
    test("/unschedule takes the time away, and isn't offered without one") {
        let desk = try Desk()
        let chip = desk.scheduled("14:00")
        expect(desk.editor.scheduling(run: "unschedule", on: [chip]))
        expect(desk.slot(chip) == nil)
        expect(desk.frame(chip).minX > 440)
        expectEqual(desk.editor.undoHistory.undoName, "Unschedule")
        expect(!desk.editor.scheduling(run: "unschedule", on: [chip]))
    },
    test("Neither is offered for another kind, with nothing picked out, or on a board with no hours") {
        let desk = try Desk()
        let drawer = desk.editor.add(Drawer(CGRect(x: 600, y: 0, width: 100, height: 100)))
        let chip = desk.chip()
        let commands = try require(desk.editor.slashCommands)
        expect(commands.command(named: "schedule", for: .selection([drawer])) == nil)
        expect(commands.command(named: "schedule", for: .everything([chip, drawer])) == nil)
        desk.editor.transact("Move to") { _ = $0.move([chip], toBoardOwnedBy: drawer) }
        desk.h.enter(drawer)
        expect(commands.command(named: "schedule", for: .selection([chip])) == nil)
    },
    test("A scheduled shape's panel says its times, with Unschedule") {
        let desk = try Desk()
        let chip = desk.scheduled("14:00"), free = desk.chip()
        let panel = try require(desk.editor.detailPanel)
        let lines = panel.statuses(for: try require(desk.editor.document[chip]))
        expectEqual(lines.map(\.text), [Slot("14:00-15:00")!.times()])
        expectEqual(panel.statuses(for: try require(desk.editor.document[free])), [])
        try require(lines.first?.actions.first).perform()
        expect(desk.slot(chip) == nil)
    },
    test("Dragging a side's foot or top changes the length by the quarter hour") {
        let desk = try Desk()
        let chip = desk.scheduled("14:00")
        desk.editor.selection = chip
        @MainActor func pull(from y: CGFloat, to: CGFloat) {
            let x = desk.frame(chip).midX
            desk.h.press(at: CGPoint(x: x, y: y))
            desk.h.drag(to: CGPoint(x: x, y: to))
            desk.h.release()
        }
        pull(from: desk.frame(chip).maxY, to: desk.frame(chip).maxY + 42)
        expectEqual(desk.slot(chip), "14:00-15:30")
        expectEqual(desk.frame(chip), CGRect(x: 100, y: top(14), width: 340, height: 115))
        pull(from: desk.frame(chip).minY, to: desk.frame(chip).minY + 38)
        expectEqual(desk.slot(chip), "14:30-15:30")
        expectEqual(desk.frame(chip).minY, top(14.5))
        desk.editor.undo()
        expectEqual(desk.slot(chip), "14:00-15:30")
        desk.editor.undo()
        expectEqual(desk.slot(chip), "14:00-15:00")
    },
    test("Times are read and typed as the person writes a day") {
        let us = Locale(identifier: "en_US"), gb = Locale(identifier: "en_GB")
        expectEqual(Slot("14:00-15:30")!.times(in: us), "2:00 – 3:30")
        expectEqual(Slot("14:00-15:30")!.times(in: gb), "14:00 – 15:30")
        func typed(_ text: String, _ locale: Locale) -> String? { Slot.typed(text, lasting: 30, in: locale)?.text }
        expectEqual(typed("2:30", us), "14:30-15:00")
        expectEqual(typed("2:30", gb), "02:30-03:00")
        expectEqual(typed("9", us), "09:00-09:30")
        expectEqual(typed("09:00-10:00", us), "09:00-10:00")
        expectEqual(typed("2pm", gb), "14:00-14:30")
        expectEqual(typed("12am", us), "00:00-00:30")
        expectEqual(typed("11:30 – 1:00", us), "11:30-13:00")
        expectEqual(typed("14:10-14:20", gb), "14:15-14:30")
        expectEqual(typed("23:55", gb), "23:30-24:00")
        for wrong in ["", "noon", "14:", "25:00", "14:00-13:00", "14:00-15:00-16:00", "1:5", "13pm"] { expect(typed(wrong, gb) == nil, wrong) }
    },
    test("Several set aside at once don't lie over one another") {
        let desk = try Desk()
        let first = desk.scheduled("14:00"), second = desk.scheduled("15:00"), third = desk.scheduled("16:00")
        @MainActor func expectApart(_ what: String) {
            let frames = [first, second, third].map(desk.frame)
            for (a, b) in [(0, 1), (0, 2), (1, 2)] { expect(!frames[a].intersects(frames[b]), "\(what): \(frames)") }
        }
        desk.editor.selectedShapeIDs = [first, second, third]
        desk.h.key(right)
        expectApart("right")
        expect([first, second, third].allSatisfy { desk.frame($0).minX > 440 })
        desk.editor.undo()
        desk.editor.selectedShapeIDs = [first, second, third]
        desk.h.key(left)
        expectApart("left")
        expect([first, second, third].allSatisfy { desk.frame($0).maxX <= -20 }, "left of the hours' labels")
        desk.editor.undo()
        desk.editor.scheduling(run: "unschedule", on: [first, second, third])
        expectApart("/unschedule")
    },
    test("/schedule on what can't change says only that, not the time it didn't get") {
        let desk = try Desk()
        var locked = ShapeRecord(id: ShapeID(), Chip(CGRect(x: 100, y: top(14), width: 123, height: 100)))
        locked[SlotProperty.self] = Slot("14:00-15:00")
        desk.editor.transact("Add") { $0.insert(AnyShapeRecord(locked)) }
        let before = desk.editor.announcements.count
        desk.editor.scheduling(run: "schedule", "16:00", on: [locked.id])
        expectEqual(desk.slot(locked.id), "14:00-15:00")
        expectEqual(Array(desk.editor.announcements.dropFirst(before)), ["Locked"])
        desk.editor.scheduling(run: "unschedule", on: [locked.id])
        expectEqual(desk.slot(locked.id), "14:00-15:00", "nor taken off")
    },
])
