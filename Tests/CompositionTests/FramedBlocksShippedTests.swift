import AppKit
import Arrows
import Calendars
import Clipboard
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import Frames
import GitHub
import Geometry
import Locking
import Mentions
import Scheduling
import Selection
import SlashCommands
import StickyNotes
import Subboards
import TestKit
import Titles

private let dayStart: Date = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return CivilDay("2026-12-28")!.start(in: calendar)
}()

// Blocks on a day with frames about: the hours say where a planned card lies, a frame's edge nudges what is put down across it, and
// what a card's time is judged by is where the person put it.

/// Today's board with a meeting from two to three.
@MainActor private final class Desk {
    let desk: CalendarDesk
    var editor: CanvasEditor { desk.editor }
    var h: EditorHarness { desk.h }
    let hours: Hours

    init() throws {
        desk = try CalendarDesk("Today", [CalendarEvent(key: EventKey("webhooks"), calendar: CalendarName(id: "w", title: "Work", color: "#1BADF8"), title: "Webhooks design",
                                                        start: dayStart.addingTimeInterval(14 * 3600), end: dayStart.addingTimeInterval(15 * 3600))])
        desk.editor.undoHistory.seal()
        hours = try require(desk.editor.hours(on: .root))
        desk.editor.viewportDidResize(to: CGSize(width: 2400, height: 1600))
        desk.editor.camera = Camera(origin: CGPoint(x: hours.lane.minX - 600, y: hours.y(ofMinute: 7 * 60)), zoom: 1)
    }

    /// A world point: `hour` of the day, `x` right of the lane's left edge.
    func at(_ hour: Double, x: CGFloat = 170) -> CGPoint { CGPoint(x: hours.lane.minX + x, y: hours.origin.y + hour * HourScale.hour) }

    func add(_ record: AnyShapeRecord) -> ShapeID {
        editor.transact { $0.insert(record) }
        editor.undoHistory.seal()
        return record.id
    }
    func block(_ slot: String) -> ShapeID {
        var record = ShapeRecord(Subboard(frame: CGRect(origin: hours.frame(of: Slot(slot)!, beside: []).origin, size: Subboard.defaultSize)))
        record[SlotProperty.self] = Slot(slot)
        return add(AnyShapeRecord(record))
    }
    func note(_ text: String, _ origin: CGPoint, _ size: CGSize = CGSize(width: 160, height: 100)) -> ShapeID {
        add(AnyShapeRecord(ShapeRecord(StickyNote(frame: CGRect(origin: origin, size: size), text: MentionText(plain: text)))))
    }
    func pull(_ number: Int, _ slot: String) -> ShapeID {
        editor.turn(GitHubKit.self, on: true)
        let size = CGSize(width: 340, height: 76)
        var record = AnyShapeRecord(ShapeRecord(PullRequestCard(frame: CGRect(origin: hours.frame(of: Slot(slot)!, beside: []).origin, size: size),
                                                                pull: PullName("acme/shop#\(number)")!)))
        record[SlotProperty.self] = Slot(slot)
        return add(record)
    }
    func pen(_ rect: CGRect, holding ids: [ShapeID] = []) -> ShapeID {
        let record = AnyShapeRecord(ShapeRecord(Frame(frame: rect)))
        editor.transact { tx in
            tx.insert(record)
            for id in ids { tx.setContainer(id, to: record.id) }
        }
        editor.undoHistory.seal()
        return record.id
    }

    /// Drags a frame by its left edge, clear of what hangs over its right one.
    func carry(_ pen: ShapeID, x: CGFloat = 0, hours: CGFloat = 0, holding keys: Modifiers = []) {
        let r = box(pen), grip = CGPoint(x: r.minX, y: r.midY)
        drag(from: grip, to: grip + CGPoint(x: x, y: hours * HourScale.hour), holding: keys)
    }
    func command(_ name: String, _ ids: [ShapeID], _ words: String = "") throws {
        try require(editor.slashCommands).run(name, for: .selection(ids), with: SlashArguments(words))
        h.wait(400)
        editor.undoHistory.seal()
    }

    func slot(_ id: ShapeID) -> String { editor.file.record(id)?[SlotProperty.self]?.text ?? "-" }
    func box(_ id: ShapeID) -> CGRect { editor.shapeContext.frame(of: id) ?? editor.frame(inFile: id) ?? .null }
    func holder(_ id: ShapeID) -> ShapeID? { editor.document[id]?.container }
    /// The frame at half past nine for two hours, 40 out from the lane on each side.
    var around: CGRect { CGRect(x: hours.lane.minX - 40, y: at(9.5).y, width: 420, height: 2 * HourScale.hour) }
    /// Down, by a quarter hour a press, or an hour with ⇧; each press a step of its own.
    func down(_ times: Int) {
        for _ in 0..<times {
            _ = h.key("\u{F701}")
            editor.keyUp(KeyStroke("\u{F701}"))
            h.wait(400)
        }
    }

    /// An arrow key pressed and let go `times` times, each a step of its own; with ⇧, an hour of the hours, ten points of anything else.
    func arrow(_ key: String, shift: Bool = false, _ times: Int = 1) {
        for _ in 0..<times {
            if shift { h.hold(.shift) }
            _ = h.key(key)
            editor.keyUp(KeyStroke(key, modifiers: shift ? .shift : []))
            if shift { h.hold([]) }
            h.wait(400)
        }
    }
    /// A resize by the top or bottom edge of `id`, let go where `hour` is, off the dot in its middle.
    func resize(_ id: ShapeID, top: Bool, to hour: Double) {
        editor.selectedShapeIDs = [id]
        h.wait(400)
        let r = box(id), grip = CGPoint(x: r.midX - 90, y: top ? r.minY : r.maxY)
        h.move(to: h.view(grip))
        drag(from: grip, to: CGPoint(x: grip.x, y: at(hour).y + (top ? HourScale.inset : -HourScale.inset)), clear: false)
    }

    /// Whether `slot` is outlined: the accent of the tab with its times, just above its top left corner.
    func outlines(_ slot: String) -> Bool {
        let drawn = renderBitmap(editor, size: CGSize(width: 2400, height: 1600))
        let frame = hours.frame(of: Slot(slot)!, beside: [])
        let at = h.view(CGPoint(x: frame.minX, y: frame.minY))
        var blue: CGFloat = 0
        for dx in 1...6 { for dy in 4...16 {
            guard let c = drawn.colorAt(x: Int(at.x) + dx, y: Int(at.y) - dy)?.usingColorSpace(.deviceRGB) else { continue }
            blue = max(blue, c.blueComponent - c.redComponent)
        } }
        return blue > 0.5
    }

    func drag(from: CGPoint, to: CGPoint, holding keys: Modifiers = [], release: Bool = true, clear: Bool = true) {
        if clear { editor.selectedShapeIDs = [] }
        h.press(at: h.view(from))
        if !keys.isEmpty { h.hold(keys) }
        h.drag(to: h.view(from + (to - from) * 0.3))
        h.drag(to: h.view(to))
        if release {
            h.release()
            h.hold([])
            h.wait(400)
        }
    }
    func drag(_ id: ShapeID, by delta: CGPoint, gripX: CGFloat? = nil, holding keys: Modifiers = [], release: Bool = true, clear: Bool = true) {
        let r = box(id)
        let grip = CGPoint(x: r.minX + (gripX ?? r.width / 2), y: r.minY + min(30, r.height / 2))
        drag(from: grip, to: grip + delta, holding: keys, release: release, clear: clear)
    }
}

@MainActor let framedBlocksShippedTests = Suite("Blocks and frames", [
    test("a frame holding a block dragged aside leaves it in the lane, over the frame's edge, and dragged again takes it an hour on") {
        let desk = try Desk(), card = desk.block("10:00-11:00"), rect = desk.around
        let pen = desk.pen(rect, holding: [card])
        let grip = CGPoint(x: rect.maxX, y: rect.midY), aside = grip + CGPoint(x: 100, y: 0)
        desk.drag(from: grip, to: aside)
        expectEqual(desk.slot(card), "10:00-11:00")
        expectEqual(desk.box(card).minX, desk.hours.lane.minX)
        expectEqual(desk.holder(card), pen)
        desk.drag(from: aside, to: aside + CGPoint(x: 0, y: HourScale.hour), release: false)
        expect(desk.outlines("11:00-12:00"))
        expect(!desk.outlines("10:00-11:00"))
        desk.h.release()
        desk.h.wait(400)
        expectEqual(desk.slot(card), "11:00-12:00")
        desk.editor.undo()
        expectEqual(desk.slot(card), "10:00-11:00")
        desk.drag(from: aside, to: aside + CGPoint(x: -100, y: 2 * HourScale.hour))
        expectEqual(desk.slot(card), "12:00-13:00")
        expectEqual(desk.holder(card), pen)
    },
    test("a frame drawn across a block leaves it its time and its place, and dragged an hour down takes it along an hour") {
        let desk = try Desk(), card = desk.block("10:00-11:00"), place = desk.box(card)
        _ = desk.h.key("f")
        desk.h.press(at: desk.h.view(desk.at(10.3, x: -60)))
        desk.h.drag(to: desk.h.view(desk.at(10.8, x: 100)))
        desk.h.drag(to: desk.h.view(desk.at(13, x: 700)))
        desk.h.release()
        desk.h.wait(400)
        desk.editor.endEditing()
        desk.h.wait(400)
        desk.editor.undoHistory.seal()
        let pen = try require(desk.editor.document.shapes.first { $0.kind == Frame.kind }).id, r = desk.box(pen)
        expectEqual(desk.slot(card), "10:00-11:00")
        expectEqual(desk.box(card), place)
        desk.drag(from: CGPoint(x: r.maxX, y: r.midY), to: CGPoint(x: r.maxX, y: r.midY + HourScale.hour))
        expectEqual(desk.slot(card), "11:00-12:00")
    },
    test("a block let go across a frame's edge has the time outlined, though the frame nudges it aside") {
        for (hours, slot) in [(2.25, "11:15-12:15"), (5.5, "14:30-15:30")] {
            let desk = try Desk(), card = desk.block("09:00-10:00"), r = desk.box(card)
            _ = desk.pen(CGRect(x: desk.hours.lane.minX - 40, y: desk.at(12).y, width: 420, height: 3 * HourScale.hour))
            let grip = CGPoint(x: r.midX, y: r.minY + 30)
            desk.drag(from: grip, to: grip + CGPoint(x: 0, y: hours * HourScale.hour), release: false)
            if slot == "11:15-12:15" { expect(desk.outlines(slot)) }
            desk.h.release()
            desk.h.wait(400)
            expectEqual(desk.slot(card), slot)
        }
    },
    test("over a locked frame nothing is outlined, as the block goes back; over the hours beside it, it is") {
        let desk = try Desk(), card = desk.block("13:00-14:00"), r = desk.box(card)
        let pen = desk.pen(desk.around)
        desk.editor.transact { $0.update(pen) { $0[LockedProperty.self] = true } }
        desk.editor.undoHistory.seal()
        let grip = CGPoint(x: r.midX, y: r.minY + 30)
        desk.drag(from: grip, to: grip + CGPoint(x: 0, y: -3 * HourScale.hour), release: false)
        expect(desk.editor.refusesDrop)
        expect(!desk.outlines("10:00-11:00"))
        desk.h.drag(to: desk.h.view(grip + CGPoint(x: 0, y: -HourScale.hour)))
        expect(!desk.editor.refusesDrop)
        expect(desk.outlines("12:00-13:00"))
        desk.h.drag(to: desk.h.view(grip + CGPoint(x: 0, y: -3 * HourScale.hour)))
        desk.h.release()
        desk.h.wait(400)
        expect(!desk.editor.refusesDrop)
        expectEqual(desk.slot(card), "13:00-14:00")
        expectEqual(desk.box(card), r)
    },
    test("a block the arrow keys move out of its frame is let go of, one they move into a frame is taken in, and undo is of both") {
        let desk = try Desk(), card = desk.block("10:00-11:00")
        let pen = desk.pen(desk.around, holding: [card])
        let later = desk.pen(CGRect(x: desk.hours.lane.minX - 40, y: desk.at(16).y, width: 420, height: 3 * HourScale.hour))
        desk.editor.selectedShapeIDs = [card]
        desk.down(3)
        expectEqual(desk.slot(card), "10:45-11:45")
        expectEqual(desk.holder(card), pen, "most of it is in it still, over the edge")
        expectEqual(desk.box(card).minY, desk.hours.frame(of: Slot("10:45-11:45")!, beside: []).minY, "and not nudged in")
        @MainActor func hours(_ times: Int) {
            desk.h.hold(.shift)
            desk.down(times)
            desk.h.hold([])
            desk.h.wait(400)
        }
        hours(1)
        expectEqual(desk.slot(card), "11:45-12:45")
        expectEqual(desk.holder(card), nil)
        let rect = desk.around, grip = CGPoint(x: rect.maxX, y: rect.midY)
        hours(5)
        expectEqual(desk.slot(card), "16:45-17:45")
        expectEqual(desk.holder(card), later)
        desk.drag(from: grip, to: grip + CGPoint(x: 0, y: HourScale.hour))
        expectEqual(desk.slot(card), "16:45-17:45", "the frame it was in takes it nowhere")
        while desk.slot(card) != "10:45-11:45" {
            guard desk.editor.undoHistory.canUndo else { return expect(false, "undone past it") }
            desk.editor.undo()
        }
        expectEqual(desk.holder(card), pen)
    },
    test("a block given a time by /schedule leaves the frame it was in, and a locked frame it lands on takes nothing and says nothing") {
        let desk = try Desk(), card = desk.block("10:00-11:00")
        _ = desk.pen(desk.around, holding: [card])
        let locked = desk.pen(CGRect(x: desk.hours.lane.minX - 40, y: desk.at(16).y, width: 420, height: 3 * HourScale.hour))
        desk.editor.transact { $0.update(locked) { $0[LockedProperty.self] = true } }
        desk.editor.undoHistory.seal()
        try require(desk.editor.slashCommands).run("schedule", for: .selection([card]), with: SlashArguments("5pm"))
        expectEqual(desk.slot(card), "17:00-18:00")
        expectEqual(desk.holder(card), nil)
        expectEqual(desk.box(card), desk.hours.frame(of: Slot("17:00-18:00")!, beside: []))
    },
    test("a block given an earlier time that runs into another's leaves the other its time, by /schedule or the arrow keys: it is only beside it") {
        for byKeys in [false, true] {
            let desk = try Desk(), first = desk.block("10:00-11:00"), other = desk.block("11:00-12:00"), beside = desk.hours
            if byKeys {
                desk.editor.selectedShapeIDs = [other]
                desk.arrow("\u{F700}", shift: true)
                desk.arrow("\u{F700}")
            } else {
                try require(desk.editor.slashCommands).run("schedule", for: .selection([other]), with: SlashArguments("9:45am-10:45am"))
                desk.h.wait(400)
            }
            expectEqual(desk.slot(other), "09:45-10:45")
            expectEqual(desk.box(other).minX, beside.lane.minX)
            expectEqual(desk.slot(first), "10:00-11:00")
            expectEqual(desk.box(first), beside.frame(of: Slot("10:00-11:00")!, beside: [Hours.Taken(slot: Slot("09:45-10:45")!, maxX: desk.box(other).maxX)]))
            desk.editor.selectedShapeIDs = [other]
            desk.arrow("\u{F701}", shift: true, 2)
            expectEqual(desk.box(first), beside.frame(of: Slot("10:00-11:00")!, beside: []), "and back in the lane as the other goes by")
        }
    },
    test("a block that goes back to its place from beside it is in no frame it doesn't lie in, though it was let go in one") {
        let desk = try Desk(), card = desk.block("10:00-11:00"), place = desk.box(card)
        let pen = desk.pen(CGRect(x: desk.hours.lane.minX + 200, y: desk.at(9).y, width: 500, height: 3 * HourScale.hour))
        desk.drag(card, by: CGPoint(x: 150, y: 2), gripX: 40)
        expectEqual(desk.box(card), place)
        expectEqual(desk.holder(card), nil)
        let r = desk.box(pen), grip = CGPoint(x: r.maxX, y: r.midY)
        desk.drag(from: grip, to: grip + CGPoint(x: 0, y: HourScale.hour))
        expectEqual(desk.slot(card), "10:00-11:00")
    },
    test("a copy of a frame shows the times of its blocks as the frame does, and they are what it is given") {
        let desk = try Desk(), card = desk.block("10:00-11:00"), rect = desk.around
        _ = desk.pen(rect, holding: [card])
        let grip = CGPoint(x: rect.maxX, y: rect.midY), were = Set(desk.editor.document.shapes.map(\.id))
        desk.h.hold(.option)
        desk.drag(from: grip, to: grip + CGPoint(x: 0, y: 6 * HourScale.hour), release: false)
        expect(desk.outlines("16:00-17:00"))
        desk.h.release()
        desk.h.hold([])
        desk.h.wait(400)
        expectEqual(desk.editor.document.shapes.filter { !were.contains($0.id) && $0.kind == Subboard.kind }.map { desk.slot($0.id) }, ["16:00-17:00"])
        expectEqual(desk.slot(card), "10:00-11:00")
    },
    test("a frame moved a little at a time takes its block as far as moved at once: down by keys, by many small drags, and aside till it's off the hours") {
        for shift in [true, false] {
            let desk = try Desk(), card = desk.block("10:00-11:00"), pen = desk.pen(desk.around, holding: [card])
            let was = desk.box(card).minY - desk.box(pen).minY
            desk.editor.selectedShapeIDs = [pen]
            desk.arrow("\u{F701}", shift: shift, 16)
            expectEqual(desk.box(pen).minY - desk.around.minY, shift ? 160 : 16)
            expectEqual(desk.slot(card), shift ? "12:00-13:00" : "10:15-11:15")
            expect(abs(desk.box(card).minY - desk.box(pen).minY - was) <= HourScale.hour / 8)
            expectEqual(desk.holder(card), pen)
        }
        let desk = try Desk(), card = desk.block("10:00-11:00"), rect = desk.around, pen = desk.pen(rect, holding: [card]), place = desk.box(card)
        var grip = CGPoint(x: rect.maxX, y: rect.midY)
        for _ in 0..<3 {
            desk.drag(from: grip, to: grip + CGPoint(x: 60, y: 0))
            grip.x += 60
        }
        expectEqual(desk.slot(card), "-", "its middle is off the lane, as after a drag of 180")
        expectEqual(desk.box(card).minX - desk.box(pen).minX, place.minX - rect.minX, "where the frame had it")
        expectEqual(desk.holder(card), pen)
    },
    test("a block beside a meeting, taken by its frame to a free hour, is in the lane there, and moved again keeps to the frame: by drags, by keys, and back") {
        for byKeys in [false, true] {
            let desk = try Desk(), card = desk.block("16:00-17:00"), lane = desk.hours.lane.minX
            try require(desk.editor.slashCommands).run("schedule", for: .selection([card]), with: SlashArguments("2pm"))
            desk.h.wait(400)
            let pen = desk.pen(CGRect(x: lane - 40, y: desk.at(13.75).y, width: 800, height: 1.5 * HourScale.hour), holding: [card])
            expectEqual(desk.box(card).minX, lane + HourScale.lane + HourScale.gap)
            for (hours, slot, isBeside) in [(-3.0, "11:00-12:00", false), (1, "12:00-13:00", false), (2, "14:00-15:00", true)] {
                if byKeys {
                    desk.editor.selectedShapeIDs = [pen]
                    let points = Int((abs(hours) * HourScale.hour).rounded()), key = hours > 0 ? "\u{F701}" : "\u{F700}"
                    desk.arrow(key, shift: true, points / 10)
                    desk.arrow(key, points % 10)
                } else {
                    let r = desk.box(pen), grip = CGPoint(x: r.maxX, y: r.midY)
                    desk.drag(from: grip, to: grip + CGPoint(x: 0, y: hours * HourScale.hour))
                }
                expectEqual(desk.slot(card), slot, byKeys ? "keys" : "drags")
                expectEqual(desk.box(card).minX, isBeside ? lane + HourScale.lane + HourScale.gap : lane)
                expectEqual(desk.holder(card), pen)
            }
        }
    },
    test("a frame nudged off another as it is let go leaves its block the time outlined, and moved a point more takes it no further") {
        let desk = try Desk(), card = desk.block("09:30-10:30")
        let pen = desk.pen(CGRect(x: desk.hours.lane.minX - 40, y: desk.at(9).y, width: 420, height: 2 * HourScale.hour), holding: [card])
        _ = desk.pen(CGRect(x: desk.hours.lane.minX - 40, y: desk.at(15.5).y, width: 420, height: 2 * HourScale.hour))
        let r = desk.box(pen), grip = CGPoint(x: r.maxX, y: r.midY)
        desk.drag(from: grip, to: grip + CGPoint(x: 0, y: 5.25 * HourScale.hour))
        expect(desk.box(pen).minY < desk.at(14.25).y, "nudged")
        expectEqual(desk.slot(card), "14:45-15:45")
        desk.editor.selectedShapeIDs = [pen]
        desk.arrow("\u{F701}")
        expectEqual(desk.slot(card), "14:45-15:45")
    },
    test("the arrow keys on a frame selected with a block in it move the block as the frame goes, and the frame alone after is no different") {
        for shift in [false, true] {
            let desk = try Desk(), card = desk.block("10:00-11:00"), other = desk.block("10:30-11:30")
            let pen = desk.pen(CGRect(x: desk.hours.lane.minX - 40, y: desk.at(9.5).y, width: 800, height: 2.5 * HourScale.hour), holding: [card, other])
            for ids in [[pen, card], [pen], [pen, card, other]] {
                desk.editor.selectedShapeIDs = ids
                desk.arrow("\u{F701}", shift: shift, 5)
            }
            expectEqual([card, other].map(desk.slot), shift ? ["12:00-13:00", "12:30-13:30"] : ["10:15-11:15", "10:45-11:45"])
            expectEqual([card, other].map(desk.holder), [pen, pen])
        }
    },
    test("a block resized by its top edge joins and leaves a frame as by its foot") {
        let desk = try Desk(), card = desk.block("12:00-13:00")
        let pen = desk.pen(CGRect(x: desk.hours.lane.minX - 40, y: desk.at(8).y, width: 420, height: 4 * HourScale.hour))
        desk.resize(card, top: true, to: 9)
        expectEqual(desk.slot(card), "09:00-13:00")
        expectEqual(desk.holder(card), pen)
        desk.resize(card, top: true, to: 11.5)
        expectEqual(desk.slot(card), "11:30-13:00")
        expectEqual(desk.holder(card), nil)
    },
    test("an agent's script that says the frame a block is in keeps it there, whatever time it gives, however often it runs") {
        let desk = try Desk(), card = desk.block("10:00-11:00"), pen = desk.pen(desk.around)
        desk.editor.transact {
            $0.update(card) { $0[TitleProperty.self] = "Reviews" }
            $0.update(pen) { $0[TitleProperty.self] = "Morning" }
        }
        desk.editor.undoHistory.seal()
        for time in ["17:00-18:00", "18:00-19:00", "17:00-18:00"] {
            _ = try drawnInProcess("subboard \"Reviews\" in \"Morning\" time-slot: \"\(time)\"", on: desk.editor)
            desk.h.wait(400)
            expectEqual(desk.slot(card), time)
            expectEqual(desk.holder(card), pen)
        }
    },
    test("two blocks dragged together that don't fit a locked frame as one still go back, and nothing is outlined over it") {
        let desk = try Desk(), long = desk.block("08:00-10:00"), short = desk.block("11:00-11:30")
        let pen = desk.pen(CGRect(x: desk.hours.lane.minX - 40, y: desk.at(15).y, width: 420, height: 2.5 * HourScale.hour))
        desk.editor.transact { $0.update(pen) { $0[LockedProperty.self] = true } }
        desk.editor.undoHistory.seal()
        desk.editor.selectedShapeIDs = [long, short]
        desk.h.wait(400)
        desk.drag(long, by: CGPoint(x: 0, y: 7.25 * HourScale.hour), gripX: 80, release: false, clear: false)
        expect(desk.editor.refusesDrop)
        expect(!desk.outlines("15:15-17:15"))
        desk.h.release()
        desk.h.wait(400)
        expectEqual([long, short].map(desk.slot), ["08:00-10:00", "11:00-11:30"])
    },
    test("a half hour card with another right under it is moved by its middle at any zoom: no arrow is drawn from the one under it") {
        for zoom in [0.5, 0.75, 1, 2] as [CGFloat] {
            let desk = try Desk()
            desk.editor.camera = Camera(origin: CGPoint(x: desk.hours.lane.minX - 100, y: desk.hours.y(ofMinute: 8 * 60)), zoom: zoom)
            let ids = [desk.pull(431, "09:00-09:30"), desk.pull(447, "09:30-10:00")]
            let sub = desk.add(AnyShapeRecord(ShapeRecord(Subboard(frame: CGRect(x: desk.hours.lane.maxX + 200, y: desk.at(12).y, width: 240, height: 160)))))
            let from = desk.box(ids[0]), to = desk.box(sub), middle = CGPoint(x: from.midX, y: from.midY)
            desk.h.move(to: desk.h.view(middle))
            desk.drag(from: middle, to: CGPoint(x: to.midX, y: to.midY))
            expectEqual(desk.editor.file.board(containing: ids[0]), BoardID(owner: sub))
            expect(!desk.editor.document.shapes.contains { $0.kind == Arrow.kind })
            expectEqual(desk.slot(ids[1]), "09:30-10:00")
        }
    },
    test("a frame keeps the block it carries though a meeting puts it out of the frame: past the meeting in three goes, and by one press") {
        let desk = try Desk(), card = desk.block("10:00-11:00"), pen = desk.pen(desk.around, holding: [card])
        for (hours, slot) in [(4.0, "14:00-15:00"), (2, "16:00-17:00"), (1, "17:00-18:00"), (-3, "14:00-15:00")] {
            desk.carry(pen, hours: hours)
            expectEqual(desk.slot(card), slot)
            expectEqual(desk.holder(card), pen)
        }
        expect(desk.box(card).minX > desk.box(pen).maxX - HourScale.lane / 2, "beside the meeting, mostly out of its frame")
        desk.editor.selectedShapeIDs = [pen]
        desk.arrow("\u{F701}")
        expectEqual(desk.holder(card), pen)
        desk.carry(pen, x: 900)
        expectEqual(desk.slot(card), "-")
        expectEqual(desk.holder(card), pen)
        expect(desk.box(pen).contains(desk.box(card)), "and off the hours it is back at its place in the frame")
    },
    test("the arrow keys on a frame moved aside, clear of a card a meeting stands beside, keep the card in it, with a card of its own selected too") {
        for isBoth in [false, true] {
            let desk = try Desk(), card = desk.pull(431, "09:00-09:30"), other = desk.pull(447, "12:30-13:00")
            try desk.command("schedule", [card], "13:45-14:15")
            let pen = desk.pen(CGRect(x: desk.hours.lane.minX - 200, y: desk.at(12).y, width: 400, height: 4 * HourScale.hour), holding: [card, other])
            desk.carry(pen, x: -165)
            expect(!desk.box(pen).intersects(desk.box(card)), "beside the meeting, clear of its frame")
            desk.editor.selectedShapeIDs = isBoth ? [pen, other] : [pen]
            desk.arrow("\u{F701}")
            expectEqual([card, other].map { desk.holder($0) }, [pen, pen])
            desk.carry(pen, hours: 2.5)
            expectEqual([card, other].map { desk.slot($0) }, ["16:15-16:45", "15:00-15:30"])
            expectEqual([card, other].map { desk.holder($0) }, [pen, pen])
        }
    },
    test("a card its frame nudges back to just where it was has the time it was put at, and leaves the frame if that has most of it out of it") {
        for wasPlanned in [false, true] {
            let desk = try Desk(), lane = desk.hours.lane.minX
            // On its foot, the gap a frame keeps inside it: any push down is nudged back there.
            let pen = CGRect(x: lane - 196, y: desk.at(13.874).y, width: 546, height: wasPlanned ? 200 : 321)
            let card = wasPlanned ? desk.block("15:15-16:15")
                : desk.add(AnyShapeRecord(ShapeRecord(Subboard(frame: CGRect(x: lane - 180, y: pen.maxY - 176, width: 240, height: 160)))))
            let frame = desk.pen(wasPlanned ? CGRect(x: pen.minX, y: desk.box(card).maxY + 16 - pen.height, width: pen.width, height: pen.height) : pen, holding: [card])
            desk.drag(card, by: CGPoint(x: 0, y: (wasPlanned ? 0.55 : 1.26) * HourScale.hour), gripX: 200, holding: .command)
            expectEqual(desk.slot(card), wasPlanned ? "15:45-16:45" : "17:30-18:30")
            expectEqual(desk.holder(card), desk.box(frame).intersection(desk.box(card)).height > desk.box(card).height / 2 ? frame : nil)
            desk.editor.undo()
            expectEqual(desk.slot(card), wasPlanned ? "15:15-16:15" : "-")
            expectEqual(desk.holder(card), frame)
        }
    },
    test("a frame moved left in two goes keeps the time of a block whose middle stays over the hours, as in one") {
        for goes in [[(-212.0, 2.0)], [(-94, 2), (-118, 0)]] {
            let desk = try Desk(), card = desk.block("16:00-17:00")
            try desk.command("schedule", [card], "2pm")
            let pen = desk.pen(CGRect(x: desk.hours.lane.minX - 40, y: desk.at(13.75).y, width: 800, height: 1.5 * HourScale.hour), holding: [card])
            for (x, hours) in goes { desk.carry(pen, x: x, hours: hours) }
            expectEqual(desk.slot(card), "16:00-17:00")
        }
    },
    test("a block hanging over its frame's edge goes as far as many small moves of the frame come to, over the right edge and the left") {
        let desk = try Desk(), card = desk.block("16:00-17:00")
        try desk.command("schedule", [card], "2pm")
        let pen = desk.pen(CGRect(x: desk.hours.lane.minX - 40, y: desk.at(9.5).y, width: 600, height: 8 * HourScale.hour), holding: [card])
        desk.editor.selectedShapeIDs = [pen]
        desk.arrow("\u{F700}", shift: true, 3)
        expectEqual(desk.slot(card), "13:30-14:30", "30 points are 23 minutes")
        let other = try Desk(), left = other.block("10:00-11:00"), aside = other.pen(other.around, holding: [left])
        other.editor.selectedShapeIDs = [aside]
        other.arrow("\u{F703}", shift: true, 8)
        other.arrow("\u{F701}", shift: true, 3)
        expectEqual(other.slot(left), "10:30-11:30")
        expectEqual(other.holder(left), aside)
    },
    test("a press undone among many small ones leaves what the rest come to") {
        let desk = try Desk(), card = desk.block("10:00-11:00"), pen = desk.pen(desk.around, holding: [card]), top = desk.box(pen).minY
        desk.editor.selectedShapeIDs = [pen]
        desk.arrow("\u{F701}", 7)
        desk.editor.undo()
        desk.h.wait(400)
        desk.editor.selectedShapeIDs = [pen]
        desk.arrow("\u{F701}", 5)
        expectEqual(desk.box(pen).minY - top, 11)
        expectEqual(desk.slot(card), "10:15-11:15")
    },
    test("a frame moved aside, undone and moved as far again leaves its block the time it had after the first, by a drag or by keys; and so redone") {
        let desk = try Desk(), card = desk.block("10:00-11:00"), pen = desk.pen(desk.around, holding: [card])
        for _ in 0..<3 {
            desk.carry(pen, x: 100)
            expectEqual(desk.slot(card), "10:00-11:00")
            desk.editor.undo()
        }
        desk.editor.redo()
        // Two hundred in all is off the hours, however it came to be. By its edge above the block, which lies over the rest of it now.
        let grip = CGPoint(x: desk.box(pen).minX, y: desk.box(pen).minY + 20)
        desk.drag(from: grip, to: grip + CGPoint(x: 100, y: 0))
        expectEqual(desk.slot(card), "-")
        desk.editor.undo()
        desk.editor.undo()
        desk.editor.selectedShapeIDs = [pen]
        for _ in 0..<2 {
            desk.arrow("\u{F703}", shift: true, 10)
            expectEqual(desk.slot(card), "10:00-11:00")
            for _ in 0..<10 { desk.editor.undo() }
        }
        expectEqual(desk.box(pen), desk.around)
    },
    test("a block dragged, or given a time, and that undone, is carried from the place it had in its frame, not from the quarter hour it lies at") {
        var ends: [String] = []
        for undone in 0..<3 {
            let desk = try Desk(), card = desk.block("10:00-11:00"), pen = desk.pen(desk.around, holding: [card])
            desk.editor.selectedShapeIDs = [pen]
            desk.arrow("\u{F701}", shift: true)
            if undone == 1 { desk.drag(card, by: CGPoint(x: 0, y: HourScale.hour), gripX: 40) }
            if undone == 2 { try desk.command("schedule", [card], "3pm") }
            if undone > 0 {
                desk.editor.undo()
                desk.h.wait(400)
            }
            desk.editor.selectedShapeIDs = [pen]
            desk.arrow("\u{F701}", shift: true)
            ends.append(desk.slot(card))
        }
        expectEqual(ends, Array(repeating: "10:15-11:15", count: 3))
    },
    test("a frame drawn across a block takes it from the one that carried it, and carries it on") {
        let desk = try Desk(), card = desk.block("10:00-11:00"), lane = desk.hours.lane.minX
        let big = desk.pen(CGRect(x: lane - 40, y: desk.at(9.5).y, width: 800, height: 3 * HourScale.hour), holding: [card])
        desk.editor.selectedShapeIDs = [big]
        desk.arrow("\u{F701}")
        desk.editor.selectedShapeIDs = []
        _ = desk.h.key("f")
        let r = desk.box(card)
        desk.drag(from: CGPoint(x: r.minX + 40, y: r.minY - 30), to: CGPoint(x: r.maxX + 40, y: r.maxY + 30))
        desk.editor.endEditing()
        desk.h.wait(400)
        let drawn = try require(desk.editor.document.shapes.last { $0.kind == Frame.kind }).id
        expect(drawn != big)
        expectEqual(desk.holder(card), drawn)
    },
    test("a frame goes on carrying a block that lies in another frame, by keys, whether or not that one has moved since") {
        for isMoved in [false, true] {
            let desk = try Desk(), card = desk.block("10:00-11:00"), lane = desk.hours.lane.minX
            let pen = desk.pen(desk.around, holding: [card])
            for _ in 0..<2 { _ = desk.block("09:45-10:45") }
            // Where the hours have the block now, well clear of the frame that holds it.
            let r = desk.box(card), other = desk.pen(CGRect(x: r.minX - 30, y: r.minY - 60, width: r.width + 60, height: 400))
            expect(!desk.box(pen).intersects(r) && r.minX > lane)
            desk.editor.selectedShapeIDs = [pen]
            desk.arrow("\u{F701}", 3)
            expectEqual(desk.holder(card), pen)
            if isMoved {
                desk.editor.selectedShapeIDs = [other]
                desk.arrow("\u{F701}", 3)
                expectEqual(desk.holder(card), pen, "it is not at the other's level")
            }
            desk.editor.selectedShapeIDs = [pen]
            desk.arrow("\u{F701}", shift: true, 8)
            expectEqual(desk.slot(card), "11:00-12:00")
            expectEqual(desk.holder(card), pen)
        }
    },
    test("a frame whose block others stand before, clear of it, takes it an hour by keys as by a drag") {
        let desk = try Desk(), card = desk.block("10:00-11:00"), pen = desk.pen(desk.around, holding: [card])
        for _ in 0..<2 { _ = desk.block("09:45-10:45") }
        expect(!desk.box(card).intersects(desk.box(pen)))
        desk.editor.selectedShapeIDs = [pen]
        desk.arrow("\u{F701}", shift: true, 8)
        expectEqual(desk.slot(card), "11:00-12:00")
        expectEqual(desk.holder(card), pen)
    },
    test("a meeting that moves among a frame's small moves, or in the middle of a drag of it, puts the block beside it, and it goes as far as the frame all the same") {
        func event(_ hour: Double) -> CalendarEvent {
            CalendarEvent(key: EventKey("webhooks"), calendar: CalendarName(id: "w", title: "Work", color: "#1BADF8"), title: "Webhooks design",
                          start: dayStart.addingTimeInterval(hour * 3600), end: dayStart.addingTimeInterval((hour + 1) * 3600))
        }
        for isDragged in [false, true] {
            let desk = try Desk(), card = desk.block("10:00-11:00"), pen = desk.pen(desk.around, holding: [card])
            let meeting = try require(desk.editor.document.shapes.first { $0.kind == MeetingCard.kind }).id
            @MainActor func move(to hour: Double) {
                desk.desk.source.events = [event(hour)]
                desk.desk.settle { abs(desk.box(meeting).minY - desk.hours.frame(of: Slot("\(Int(hour)):00-\(Int(hour) + 1):00")!, beside: []).minY) < 1 }
            }
            if isDragged {
                let grip = CGPoint(x: desk.box(pen).minX, y: desk.box(pen).minY + 20)
                desk.drag(from: grip, to: grip + CGPoint(x: 0, y: HourScale.hour / 2), release: false)
                move(to: 11)
                desk.h.drag(to: desk.h.view(grip + CGPoint(x: 0, y: HourScale.hour)))
                expect(desk.outlines("11:00-12:00") || desk.box(card).minX > desk.hours.lane.minX)
                desk.h.release()
                desk.h.wait(400)
            } else {
                desk.editor.selectedShapeIDs = [pen]
                desk.arrow("\u{F701}", shift: true, 4)
                move(to: 11)
                desk.arrow("\u{F701}", shift: true, 4)
            }
            expectEqual(desk.slot(meeting), "-")
            expectEqual(desk.slot(card), "11:00-12:00")
            expectEqual(desk.holder(card), pen)
            expect(!desk.box(card).intersects(desk.box(meeting)), "\(desk.box(card)) and \(desk.box(meeting))")
        }
    },
    test("a frame cut and pasted has its block at the time it had, and carries it on from there") {
        let desk = try Desk(), card = desk.block("10:00-11:00"), pen = desk.pen(desk.around, holding: [card])
        desk.editor.selectedShapeIDs = [pen]
        desk.arrow("\u{F701}", shift: true, 2)
        desk.editor.cutSelection()
        expectEqual(desk.editor.file.record(card)?.id, nil)
        desk.editor.paste()
        desk.h.wait(400)
        let frame = try require(desk.editor.document.shapes.last { $0.kind == Frame.kind }).id
        let held = try require(desk.editor.document.shapes.last { $0.kind == Subboard.kind }).id
        expectEqual(desk.holder(held), frame)
        expectEqual(desk.slot(held), "10:15-11:15")
        let grip = CGPoint(x: desk.box(frame).minX, y: desk.box(frame).minY + 20)
        desk.drag(from: grip, to: grip + CGPoint(x: 0, y: HourScale.hour))
        expectEqual(desk.slot(held), "11:15-12:15")
        expectEqual(desk.holder(held), frame)
    },
    test("a frame's copy holds the copy of its block, though a meeting puts that out of it, and the frame its own") {
        for isDuplicate in [false, true] {
            let desk = try Desk(), card = desk.block("10:00-11:00"), pen = desk.pen(desk.around, holding: [card])
            if isDuplicate {
                desk.editor.selectedShapeIDs = [pen]
                desk.editor.perform(.duplicate)
                desk.h.wait(400)
            } else {
                desk.h.hold(.option)
                desk.carry(pen, hours: 4)
            }
            let copy = try require(desk.editor.document.shapes.first { $0.kind == Frame.kind && $0.id != pen }).id
            let twin = try require(desk.editor.document.shapes.first { $0.kind == Subboard.kind && $0.id != card }).id
            expectEqual(desk.holder(twin), copy)
            expectEqual(desk.holder(card), pen)
            expectEqual(desk.slot(twin), isDuplicate ? "10:15-11:15" : "14:00-15:00")
        }
    },
    test("a frame's copy, a duplicate or dragged away, takes no block that only lies under it, nor changes its time") {
        for isDuplicate in [true, false] {
            let desk = try Desk(), first = desk.block("10:00-11:00"), other = desk.block("10:30-11:30")
            let pen = desk.pen(desk.around, holding: [first])
            try desk.command("unschedule", [first])
            expectEqual(desk.box(other).minX, desk.hours.lane.minX)
            expectEqual(desk.holder(other), nil)
            let was = desk.box(other)
            if isDuplicate {
                desk.editor.selectedShapeIDs = [pen]
                desk.editor.perform(.duplicate)
                desk.h.wait(400)
            } else {
                desk.h.hold(.option)
                desk.carry(pen, x: 900, hours: 5)
            }
            expectEqual(desk.editor.document.shapes.filter { $0.kind == Frame.kind }.count, 2)
            expectEqual(desk.slot(other), "10:30-11:30")
            expectEqual(desk.box(other), was)
            expectEqual(desk.holder(other), nil)
        }
    },
    test("a card let go off the hours is in a frame by the size it has there: in one it fits now, and one it was let go in makes room") {
        let desk = try Desk(), long = desk.pull(431, "09:00-13:00"), right = desk.hours.lane.maxX + 300
        let pen = desk.pen(CGRect(x: right, y: desk.at(10).y, width: 500, height: 220))
        desk.drag(long, by: CGPoint(x: right + 60 - desk.box(long).minX, y: desk.at(10).y + 40 - desk.box(long).minY))
        expectEqual(desk.slot(long), "-")
        expectEqual(desk.holder(long), pen)
        expect(desk.box(pen).contains(desk.box(long)))

        let hour = desk.block("16:00-17:00"), small = desk.pen(CGRect(x: right, y: desk.at(15).y, width: 300, height: 350))
        desk.drag(hour, by: CGPoint(x: right + 30 - desk.box(hour).minX, y: desk.at(15).y + 60 - desk.box(hour).minY), gripX: 30)
        expectEqual(desk.holder(hour), small, "240 wide off the hours")

        let short = desk.pull(447, "13:00-14:00"), low = desk.pen(CGRect(x: right + 600, y: desk.at(12).y, width: 420, height: 100))
        desk.drag(short, by: CGPoint(x: right + 630 - desk.box(short).minX, y: desk.at(12).y + 10 - desk.box(short).minY))
        expectEqual(desk.holder(short), low)
        expect(desk.box(low).contains(desk.box(short)), "\(desk.box(low)) \(desk.box(short))")
    },
    test("half hour cards off the hours lie clear of each other: let go together, and in the frame that took them, which grows to hold them") {
        let desk = try Desk(), loose = [desk.pull(431, "09:00-09:30"), desk.pull(447, "09:30-10:00")]
        desk.editor.selectedShapeIDs = loose
        desk.h.wait(400)
        desk.drag(loose[0], by: CGPoint(x: 900, y: 0), clear: false)
        expectEqual(loose.map(desk.slot), ["-", "-"])
        expect(!desk.box(loose[0]).intersects(desk.box(loose[1])))
        expect(desk.box(loose[0]).minY < desk.box(loose[1]).minY)

        let held = [desk.pull(452, "10:00-10:30"), desk.pull(453, "10:30-11:00"), desk.pull(454, "11:00-11:30")]
        let pen = desk.pen(CGRect(x: desk.hours.lane.minX - 40, y: desk.at(9.75).y, width: 420, height: 2 * HourScale.hour), holding: held)
        desk.carry(pen, x: -900)
        expectEqual(held.map(desk.slot), ["-", "-", "-"])
        expectEqual(held.map(desk.holder), [pen, pen, pen])
        for (one, next) in zip(held, held.dropFirst()) { expect(desk.box(one).maxY <= desk.box(next).minY) }
        for id in held { expect(desk.box(pen).contains(desk.box(id))) }
        desk.editor.undo()
        expectEqual(held.map(desk.slot), ["10:00-10:30", "10:30-11:00", "11:00-11:30"])
        expectEqual(desk.box(pen).height, 2 * HourScale.hour)
    },
    test("a locked block goes with its frame, and its time with it: to another hour, and off the hours, where nothing calls it back") {
        let desk = try Desk(), card = desk.block("10:00-11:00"), other = desk.block("16:00-17:00"), pen = desk.pen(desk.around, holding: [card])
        desk.editor.transact { $0.update(card) { $0[LockedProperty.self] = true } }
        desk.editor.undoHistory.seal()
        desk.carry(pen, hours: 1.1)
        expectEqual(desk.slot(card), "11:00-12:00")
        expectEqual(desk.box(card).minY, desk.hours.frame(of: Slot("11:00-12:00")!, beside: []).minY)
        desk.carry(pen, x: -900)
        expectEqual(desk.slot(card), "-")
        desk.editor.transact { $0.update(card) { $0[LockedProperty.self] = nil } }
        desk.editor.selectedShapeIDs = [other]
        desk.arrow("\u{F701}")
        expect(desk.box(pen).contains(desk.box(card).origin))
        expectEqual(desk.holder(card), pen)
    },
])
