import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import Scheduling
import Selection
import SlashCommands
import TestKit

// A block made on empty hours: drawn with a drag, put down with a double-click, or round what's let go there. A crate is what one is here, and
// a drawer something that can't have a time itself.

extension Desk {
    /// A drag over the hours from one height to another, its ends given as hours.
    func draw(from: Double, to: Double, x: CGFloat = 270, toX: CGFloat? = nil, release: Bool = true) {
        h.press(at: CGPoint(x: x, y: hour(from)))
        h.drag(to: CGPoint(x: toX ?? x, y: hour((from + to) / 2)))
        h.drag(to: CGPoint(x: toX ?? x, y: hour(to)))
        if release { h.release() }
    }
    func hour(_ hour: Double) -> CGFloat { CGFloat(hour) * HourScale.hour }
    var crates: [ShapeID] { editor.document.shapes.filter { $0.kind == Crate.kind }.map(\.id) }
    var times: [String?] { crates.map(slot) }
    func drawer(at origin: CGPoint = CGPoint(x: 700, y: 700)) -> ShapeID { editor.add(Drawer(CGRect(origin: origin, size: CGSize(width: 120, height: 80)))) }
    func inside(_ id: ShapeID) -> Set<ShapeID> { Set(editor.file[BoardID(owner: id)].shapes.map(\.id)) }
    func isWashed(at point: CGPoint, _ body: () -> Void) -> Bool {
        @MainActor func color() -> NSColor? { renderBitmap(editor, size: CGSize(width: 1000, height: 1400)).colorAt(x: Int(point.x), y: Int(point.y)) }
        let plain = color()
        body()
        return color() != plain
    }
}

@MainActor let blockTests = Suite("A block drawn on empty hours", [
    test("A drag down or up makes one from the quarter hour nearest the press to the one nearest the pointer, in one step") {
        for (from, to, slot) in [(13.05, 14.55, "13:00-14:30"), (14.55, 13.05, "13:00-14:30"), (13.0, 13.1, "13:00-13:15"), (13.0, 12.9, "12:45-13:00"),
                                 (17.95, 18.6, "17:45-18:00"), (8.5, 6, "08:00-08:30")] {
            let desk = try Desk(blocks: true)
            desk.draw(from: from, to: to)
            expectEqual(desk.times, [slot], "\(from) to \(to)")
            let crate = try require(desk.crates.first)
            expectEqual(desk.frame(crate), testHours.frame(of: Slot(slot)!))
            expectEqual(desk.editor.document[crate]?.box?.size, Desk.crateSize, "its own size waits")
            expectEqual(desk.editor.selectedShapeIDs, [crate])
            desk.editor.undo()
            expectEqual(desk.crates, [])
            expect(!desk.editor.canUndo)
            desk.editor.redo()
            expectEqual(desk.times, [slot])
        }
    },
    test("It's outlined as it's drawn; off to the side or with Escape nothing is made and no step is left") {
        let desk = try Desk(blocks: true)
        expect(desk.isWashed(at: CGPoint(x: 400, y: desk.hour(13.5))) { desk.draw(from: 13, to: 14, release: false) })
        desk.h.escape()
        desk.h.release()
        expectEqual(desk.crates, [])
        desk.draw(from: 13, to: 14, toX: 900)
        expectEqual(desk.crates, [])
        desk.draw(from: 13, to: 14, toX: -100)
        expectEqual(desk.crates, [])
        expect(!desk.editor.canUndo)
        expect(desk.editor.session == nil)
    },
    test("Drawn over what is there it lies beside it, and an edge that isn't on the quarter hour is met") {
        let desk = try Desk(blocks: true)
        desk.draw(from: 9.5, to: 10.5)
        expectEqual(desk.times, ["09:30-10:30"])
        expectEqual(desk.frame(desk.crates[0]).minX, 446, "right of the meeting")
        let odd = desk.chip()
        desk.editor.transact { $0.update(odd) { $0[SlotProperty.self] = Slot("13:00-13:50") } }
        desk.draw(from: 13.86, to: 14.5)
        expectEqual(desk.times.last ?? nil, "13:50-14:30")
        expectEqual(desk.frame(desk.crates[1]).minX, 100)
    },
    test("With ⌘ or ⇧ held, from beside the hours, or on a board that can't take one, a drag selects as anywhere") {
        let desk = try Desk(blocks: true)
        let drawer = desk.drawer(at: CGPoint(x: 200, y: desk.hour(15)))
        for held in [Modifiers.command, .shift] {
            desk.editor.selection = nil
            desk.h.hold(held)
            desk.draw(from: 14.5, to: 16.5, x: 105, toX: 435)
            desk.h.hold([])
            expectEqual(desk.crates, [])
            expectEqual(desk.editor.selectedShapeIDs, [drawer])
        }
        desk.h.wait(200)    // a key counts a moment after it's let go
        desk.editor.selection = nil
        desk.draw(from: 14.5, to: 15.5, x: 90, toX: 300)
        expectEqual(desk.crates, [])
        expectEqual(desk.editor.selectedShapeIDs, [drawer])
        let plain = try Desk()
        plain.draw(from: 13, to: 14)
        expectEqual(plain.editor.document.shapes.count, 0, "nothing claims it")
    },
    test("A double-click puts one down as a tool's click does, an hour or till what's next; beside the hours it's the canvas's") {
        let desk = try Desk(blocks: true)
        @MainActor func doubleClick(_ point: CGPoint) {
            desk.h.click(at: point)
            desk.h.click(at: point, clickCount: 2)
        }
        doubleClick(CGPoint(x: 270, y: desk.hour(14.1)))
        expectEqual(desk.times, ["14:00-15:00"])
        doubleClick(CGPoint(x: 270, y: desk.hour(9.6)))
        expectEqual(desk.times.last ?? nil, "09:30-10:00", "till the meeting")
        doubleClick(CGPoint(x: 700, y: desk.hour(16)))
        expectEqual(desk.crates.count, 2)
        desk.editor.undo()
        expectEqual(desk.times, ["14:00-15:00"])
    },
    test("A press in a container over the hours is the container's") {
        let desk = try Desk([CorralsPlugin()], blocks: true)
        _ = desk.editor.add(Corral(CGRect(x: 60, y: desk.hour(13), width: 900, height: 260)))
        desk.draw(from: 13.5, to: 14.5)
        expectEqual(desk.crates, [])
        desk.draw(from: 12, to: 12.5)
        expectEqual(desk.times, ["12:00-12:30"])
    },
    test("One new to the hours stops at what is next, however it came; one with a time keeps its length") {
        let desk = try Desk()
        let clicked = desk.click(CGPoint(x: 270, y: desk.hour(9.6)))
        expectEqual(desk.slot(clicked), "09:30-10:00")
        desk.editor.deleteShapes([clicked])
        let dragged = desk.chip()
        desk.drag([dragged], to: CGPoint(x: 100, y: top(9.25)))
        expectEqual(desk.slot(dragged), "09:15-10:00")
        desk.drag([dragged], to: CGPoint(x: 100, y: top(9.5)))
        expectEqual(desk.slot(dragged), "09:30-10:15", "as long as it was")
        desk.editor.deleteShapes([dragged])
        let typed = desk.chip(), said = desk.chip(at: CGPoint(x: 600, y: 900))
        desk.editor.scheduling(run: "schedule", "9:15", on: [typed])
        expectEqual(desk.slot(typed), "09:15-10:00")
        desk.editor.scheduling(run: "schedule", "9:15-10:15", on: [said])
        expectEqual(desk.slot(said), "09:15-10:15", "as it was typed")
        desk.editor.deleteShapes([typed, said])
        let beside = desk.chip(), late = desk.chip(at: CGPoint(x: 600, y: 900))
        desk.editor.scheduling(run: "schedule", "10:15", on: [beside])
        expectEqual(desk.slot(beside), "10:15-11:15", "beside what's on already")
        desk.editor.deleteShapes([beside])
        desk.editor.scheduling(run: "schedule", "9:50", on: [late])
        expectEqual(desk.slot(late), "09:45-10:00", "from the quarter hour")
        let clicks = [desk.click(CGPoint(x: 270, y: desk.hour(9.1))), desk.click(CGPoint(x: 500, y: desk.hour(9.1)))]
        expectEqual(clicks.map(desk.slot), ["09:00-09:45", "09:00-10:00"], "right of what's there, beside it")
    },
])

@MainActor let blockDropTests = Suite("What's let go on empty hours", [
    test("One that can't have a time goes in a block there, back where it was till then, in one step") {
        let desk = try Desk(blocks: true)
        let drawer = desk.drawer(), before = desk.editor.document
        desk.editor.undoHistory.seal()
        expect(desk.isWashed(at: CGPoint(x: 120, y: desk.hour(14.8))) { desk.drag([drawer], to: CGPoint(x: 200, y: top(14)), release: false) })
        expect(desk.editor.makesOnDrop)
        desk.h.release()
        expect(!desk.editor.makesOnDrop)
        let crate = try require(desk.crates.first)
        expectEqual(desk.slot(crate), "14:00-15:00")
        expectEqual(desk.frame(crate), testHours.frame(of: Slot("14:00-15:00")!))
        expectEqual(desk.inside(crate), [drawer])
        expectEqual(desk.editor.selectedShapeIDs, [crate])
        expectEqual(desk.editor.undoHistory.undoName, "Add Crate")
        desk.editor.undo()
        expectEqual(desk.editor.document, before)
        desk.editor.redo()
        expectEqual(desk.inside(crate), [drawer])
        expectEqual(desk.slot(crate), "14:00-15:00")
    },
    test("What could have a time goes in with one that can't, and by itself takes the time") {
        let desk = try Desk(blocks: true)
        let drawer = desk.drawer(), chip = desk.chip(at: CGPoint(x: 850, y: 700)), planned = desk.scheduled("16:00")
        desk.drag([drawer, chip, planned], to: CGPoint(x: 200, y: top(9.25)))
        expectEqual(desk.times, ["09:15-10:00"], "till the meeting")
        expectEqual(desk.inside(desk.crates[0]), [drawer, chip, planned])
        expectEqual(desk.editor.file.record(planned)?[SlotProperty.self], nil)
        let alone = desk.chip()
        desk.drag([alone], to: CGPoint(x: 200, y: top(13)))
        expectEqual(desk.slot(alone), "13:00-14:00")
        expectEqual(desk.crates.count, 1)
    },
    test("⌘ lays it down there, and one that lay there is moved about; Escape puts it back") {
        let desk = try Desk(blocks: true)
        let drawer = desk.drawer()
        desk.drag([drawer], to: CGPoint(x: 200, y: top(14)), release: false)
        desk.h.hold(.command)
        expect(!desk.editor.makesOnDrop)
        desk.h.release()
        desk.h.hold([])
        desk.h.wait(400)
        expectEqual(desk.crates, [])
        expectEqual(desk.origin(drawer), CGPoint(x: 200, y: top(14)))
        desk.drag([drawer], to: CGPoint(x: 220, y: top(15)))
        expectEqual(desk.crates, [])
        expectEqual(desk.origin(drawer), CGPoint(x: 220, y: top(15)))
        let other = desk.drawer(), at = desk.origin(other)
        desk.drag([other], to: CGPoint(x: 200, y: top(12)), release: false)
        desk.h.escape()
        desk.h.release()
        expectEqual(desk.origin(other), at)
        expectEqual(desk.crates, [])
    },
    test("Nothing is made over a shape, off the hours, or of a container; one that can't change stays, and so does the rest") {
        let desk = try Desk([CorralsPlugin()], blocks: true)
        let chip = desk.scheduled("14:00"), drawer = desk.drawer()
        desk.drag([drawer], to: CGPoint(x: 200, y: top(14.2)))
        expectEqual(desk.crates, [])
        expectEqual(desk.slot(chip), "14:00-15:00")
        desk.drag([drawer], to: CGPoint(x: 700, y: top(12)))
        expectEqual(desk.crates, [])
        let pen = desk.editor.add(Corral(CGRect(x: 700, y: 1000, width: 200, height: 120)))
        desk.drag([pen], to: CGPoint(x: 200, y: top(12)))
        expectEqual(desk.crates, [])
    },
    test("Out of a container onto the hours, the block is the board's") {
        let desk = try Desk([CorralsPlugin()], blocks: true)
        let pen = desk.editor.add(Corral(CGRect(x: 600, y: 600, width: 300, height: 300))), drawer = desk.drawer()
        desk.editor.transact { $0.setContainer(drawer, to: pen) }
        desk.editor.undoHistory.seal()
        desk.drag([drawer], to: CGPoint(x: 200, y: top(12)))
        let crate = try require(desk.crates.first)
        expectEqual(desk.editor.document[crate]?.container, nil)
        expectEqual(desk.slot(crate), "12:00-13:00")
        expectEqual(desk.frame(crate).minX, 100)
        desk.editor.undo()
        expectEqual(desk.editor.document[drawer]?.container, pen)
    },
    test("/schedule makes one of what can't have a time, with an end or till what's next, and isn't offered of a container") {
        let desk = try Desk([CorralsPlugin()], blocks: true)
        let drawer = desk.drawer()
        expect(desk.editor.scheduling(run: "schedule", "14-15:30", on: [drawer]))
        expectEqual(desk.times, ["14:00-15:30"])
        expectEqual(desk.inside(desk.crates[0]), [drawer])
        let more = desk.drawer(), chip = desk.chip()
        expect(desk.editor.scheduling(run: "schedule", "9:15", on: [more, chip]))
        expectEqual(desk.times.last ?? nil, "09:15-10:00")
        let pen = desk.editor.add(Corral(CGRect(x: 600, y: 600, width: 300, height: 300)))
        @MainActor func offered(_ desk: Desk, _ ids: [ShapeID]) -> Bool {
            desk.editor.slashCommands!.commands(for: .selection(ids)).contains { $0.name == "schedule" }
        }
        expect(!offered(desk, [pen]))
        let plain = try Desk()
        expect(!offered(plain, [plain.drawer()]), "with nothing to make one of")
    },
])
