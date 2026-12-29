import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import Scheduling
import Selection
import TestKit

@MainActor let pointerTests = Suite("Taking a time by the pointer", [
    test("A shape with no time takes the quarter hour nearest the pointer, however far down it's held; one with a time goes by its top") {
        let desk = try Desk()
        let chip = desk.chip()
        desk.drag([chip], to: CGPoint(x: 100, y: top(14)), down: 76)
        expectEqual(desk.slot(chip), "15:00-16:00")
        desk.drag([chip], to: CGPoint(x: 100, y: top(11.5)))
        expectEqual(desk.slot(chip), "11:30-12:30")
    },
    test("Several move together: the one pressed goes by the pointer, and the others by as much from where they lie") {
        let desk = try Desk()
        let first = desk.chip(), second = desk.chip(at: CGPoint(x: 600, y: 934))
        desk.drag([second, first], to: CGPoint(x: 100, y: top(15) + 1), down: 78)
        // The pointer is an hour down the second, which lies three hours under the first.
        expectEqual(desk.slot(second), "16:00-17:00")
        expectEqual(desk.slot(first), "13:00-14:00")
    },
    test("The pointer has to be over the lane or what stands there, or just beside that; the shape's middle doesn't") {
        let desk = try Desk()
        let chip = desk.chip()
        // Held at its middle, 100 right of its left edge: pointer at x 430, the middle past the lane's end at 440.
        desk.drag([chip], to: CGPoint(x: 330, y: top(14)))
        expectEqual(desk.slot(chip), "14:00-15:00")
        desk.drag([chip], to: CGPoint(x: 900, y: top(14)))
        // Nothing is at 14:00, so right of the lane is off the hours.
        desk.drag([chip], to: CGPoint(x: 345, y: top(14)))
        expect(desk.slot(chip) == nil, desk.slot(chip) ?? "")
        desk.drag([chip], to: CGPoint(x: 900, y: top(14)))
        // The meeting is at 10:30: beside it as far as the middle of a shape put there (446 to 616), and no farther.
        desk.drag([chip], to: CGPoint(x: 516, y: top(10.5)))
        expectEqual(desk.slot(chip), "10:30-11:30")
        expectEqual(desk.origin(chip)?.x, 446)
        desk.drag([chip], to: CGPoint(x: 900, y: top(14)))
        desk.drag([chip], to: CGPoint(x: 518, y: top(10.5)))
        expect(desk.slot(chip) == nil, desk.slot(chip) ?? "")
    },
    test("One with a time keeps one while its own middle is over the lane, wherever it's held and however far aside the pointer is") {
        let desk = try Desk()
        for hold in [10.0, 170, 330] {
            let chip = desk.scheduled("14:00"), frame = desk.frame(chip), grip = CGPoint(x: frame.minX + hold, y: frame.minY + 30)
            for drift in [160.0, -160] {
                desk.editor.selectedShapeIDs = [chip]
                desk.h.press(at: grip)
                desk.h.drag(to: grip + CGPoint(x: drift / 2, y: 60))
                desk.h.drag(to: grip + CGPoint(x: drift, y: 156))
                desk.h.release()
                expectEqual(desk.slot(chip), "16:00-17:00", "held \(hold) in, \(drift) aside")
                desk.editor.undo()
            }
            // Shift keeps it in the lane, and the pointer goes where it likes.
            desk.editor.selectedShapeIDs = [chip]
            desk.h.press(at: grip)
            desk.h.hold(.shift)
            desk.h.drag(to: grip + CGPoint(x: 0, y: 60))
            desk.h.drag(to: grip + CGPoint(x: 130, y: 156))
            desk.h.release()
            desk.h.hold([])
            // Shift let go is still held for a moment.
            desk.h.wait(400)
            expectEqual(desk.slot(chip), "16:00-17:00", "held \(hold) in, Shift down")
            desk.editor.deleteShapes([chip])
        }
    },
    test("Those in a container that is dragged go by where they lie, wherever it's held, and are outlined as they'll be") {
        let desk = try Desk([CorralsPlugin()])
        let first = desk.scheduled("13:00"), second = desk.scheduled("14:00")
        let pen = desk.editor.add(Corral(CGRect(x: 60, y: top(13) - 40, width: 900, height: 260)))
        desk.editor.transact("In") { for id in [first, second] { $0.setContainer(id, to: pen) } }
        desk.editor.undoHistory.seal()
        // By its right end, far from the lane.
        let grip = CGPoint(x: 930, y: top(13) + 190)
        desk.editor.selectedShapeIDs = [pen]
        desk.h.press(at: grip)
        desk.h.drag(to: grip + CGPoint(x: 4, y: 40))
        desk.h.drag(to: grip + CGPoint(x: 6, y: 80))
        // Left of the second, which is 6 off to the right of its slot, and nothing else there.
        let drawn = renderBitmap(desk.editor, size: CGSize(width: 1000, height: 1400)), y = Int(top(15)) + 40
        expect(drawn.colorAt(x: 103, y: y) != drawn.colorAt(x: 700, y: y), "outlined at 15:00")
        desk.h.release()
        expectEqual([first, second].map(desk.slot), ["14:00-15:00", "15:00-16:00"])
        expectEqual([first, second].map { desk.frame($0).width }, [HourScale.lane, HourScale.lane])
        desk.editor.undo()
        expectEqual([first, second].map(desk.slot), ["13:00-14:00", "14:00-15:00"])
    },
    test("One parked just beside what stands at a time can be nudged there, and takes the time once it has been away") {
        let desk = try Desk()
        let chip = desk.chip(at: CGPoint(x: 450, y: top(10)))
        desk.drag([chip], to: CGPoint(x: 460, y: top(10) + 4))
        expect(desk.slot(chip) == nil, desk.slot(chip) ?? "")
        expectEqual(desk.origin(chip), CGPoint(x: 460, y: top(10) + 4))
        // Out of that place and back in one press.
        desk.drag([chip], to: CGPoint(x: 800, y: top(10)), release: false)
        desk.h.drag(to: desk.h.view(CGPoint(x: 560, y: top(10) + 2)))
        desk.h.release()
        expectEqual(desk.slot(chip), "10:00-11:00")
    },
    test("One just unscheduled can be nudged where it was set down") {
        let desk = try Desk()
        let chip = desk.scheduled("10:00")
        desk.editor.scheduling(run: "unschedule", on: [chip])
        let down = try require(desk.origin(chip))
        // Held by its left edge, the pointer is where one put beside the meeting would lie.
        desk.editor.selectedShapeIDs = []
        desk.h.press(at: down + CGPoint(x: 10, y: 10))
        desk.h.drag(to: down + CGPoint(x: 18, y: 14))
        desk.h.release()
        expect(desk.slot(chip) == nil, desk.slot(chip) ?? "")
    },
    test("One parked beside takes a time once the pointer is over the lane") {
        let desk = try Desk()
        let chip = desk.chip(at: CGPoint(x: 450, y: top(10)))
        desk.drag([chip], to: CGPoint(x: 200, y: top(10)))
        expectEqual(desk.slot(chip), "10:00-11:00")
    },
])

@MainActor let toolTests = Suite("A tool on the hours", [
    test("A click gives the half hour it's in, an hour, in the placement's step, before the press is over") {
        let desk = try Desk()
        let chip = desk.click(CGPoint(x: 270, y: top(14) + 56))
        expectEqual(desk.slot(chip), "14:30-15:30")
        expectEqual(desk.frame(chip), CGRect(x: 100, y: top(14.5), width: 340, height: 76))
        expectEqual(desk.editor.undoHistory.undoName, "Add Chip")
        desk.editor.undo()
        expect(desk.editor.document[chip] == nil, "one step")
    },
    test("A click just under what ends inside the half hour starts as that ends") {
        let desk = try Desk()
        _ = desk.scheduled("15:00-15:45")
        let chip = desk.click(CGPoint(x: 270, y: top(15.75) + 4))
        expectEqual(desk.slot(chip), "15:45-16:45")
        expectEqual(desk.origin(chip)?.x, 100)
    },
    test("A click beside what stands there goes beside it, and what else is at its time is laid out with it") {
        let desk = try Desk()
        let beside = desk.click(CGPoint(x: 500, y: top(10.5) + 10))
        expectEqual(desk.slot(beside), "10:30-11:30")
        expectEqual(desk.origin(beside)?.x, 446)
        let later = desk.scheduled("14:30-15:30")
        let earlier = desk.click(CGPoint(x: 500, y: top(14) + 10))
        expectEqual(desk.slot(earlier), "14:00-15:00")
        expectEqual(desk.origin(earlier)?.x, 100)
        expectEqual(desk.origin(later)?.x, 446)
    },
    test("A click off the hours gives no time") {
        let desk = try Desk()
        for point in [CGPoint(x: 500, y: top(14)), CGPoint(x: 900, y: top(10.5)), CGPoint(x: 270, y: top(8) - 100)] {
            let chip = desk.click(point)
            expect(desk.slot(chip) == nil, "\(point): \(desk.slot(chip) ?? "")")
        }
    },
    test("Dragged before it's let go, it takes the time it's let go at, outlined as it's dragged; Escape leaves nothing") {
        let desk = try Desk()
        @MainActor func wash() -> NSColor? { renderBitmap(desk.editor, size: CGSize(width: 1000, height: 1400)).colorAt(x: 110, y: Int(top(12)) + 70) }
        let plain = wash()
        _ = desk.h.key("j")
        desk.h.press(at: CGPoint(x: 700, y: top(9)))
        desk.h.drag(to: CGPoint(x: 270, y: top(12) + 20))
        expect(wash() != plain, "outlined at 12:00")
        desk.h.release()
        let chip = try require(desk.editor.document.shapes.first).id
        expectEqual(desk.slot(chip), "12:00-13:00")
        desk.editor.undo()
        _ = desk.h.key("j")
        desk.h.press(at: CGPoint(x: 700, y: top(9)))
        desk.h.drag(to: CGPoint(x: 270, y: top(12) + 20))
        desk.h.escape()
        desk.h.release()
        expect(desk.editor.document.shapes.isEmpty)
    },
    test("Insert in the middle of the view gives a time where that lies on the hours, not beside them") {
        let desk = try Desk()
        @MainActor func insert(middle: CGPoint) throws -> String? {
            desk.editor.viewportDidResize(to: CGSize(width: middle.x * 2, height: middle.y * 2))
            let before = Set(desk.editor.document.shapes.map(\.id))
            expect(desk.editor.insert(ToolID(placing: Chip.kind), beside: []))
            let id = desk.editor.document.shapes.first(where: { !before.contains($0.id) })!.id
            defer { desk.editor.undo() }
            return desk.slot(id)
        }
        expectEqual(try insert(middle: CGPoint(x: 270, y: top(14) + 10)), "14:00-15:00")
        expectEqual(try insert(middle: CGPoint(x: 500, y: top(10.5) + 10)), nil)
    },
    test("Return with the tool puts it at the pointer, with the time there") {
        let desk = try Desk()
        _ = desk.h.key("j")
        desk.h.move(to: CGPoint(x: 500, y: top(10.5) + 10))
        expect(desk.editor.placeAtKeyboard())
        expectEqual(desk.slot(try require(desk.editor.document.shapes.first).id), "10:30-11:30")
    },
])

@MainActor let grownTests = Suite("Grown past their slots", [
    test("One with a time that a container is put down over keeps it, and its place, whoever holds it then") {
        let desk = try Desk([CorralsPlugin()])
        let chip = desk.scheduled("14:00"), place = desk.frame(chip)
        let pen = desk.editor.add(Corral(CGRect(x: 1200, y: 100, width: 900, height: 300)))
        desk.editor.undoHistory.seal()
        // Its top edge across the chip, most of which is inside: it's nudged down into it, by more than a quarter hour.
        desk.editor.selectedShapeIDs = [pen]
        desk.h.press(at: CGPoint(x: 1300, y: 390))
        desk.h.drag(to: CGPoint(x: 700, y: 500))
        desk.h.drag(to: CGPoint(x: 1300 - 1140, y: 390 + top(14) + 20 - 100))
        desk.h.release()
        expectEqual(desk.editor.document[pen]?.box?.origin, CGPoint(x: 60, y: top(14) + 20))
        expectEqual(desk.editor.document[chip]?.container, pen, "it was taken in")
        expectEqual(desk.slot(chip), "14:00-15:00")
        expectEqual(desk.frame(chip), place)
        desk.editor.undo()
        expectEqual(desk.editor.document[chip]?.container, nil)
        expectEqual(desk.frame(chip), place)
    },
    test("Shapes that lose their time on a board without hours, and then lie on each other, are laid in a column by when they started") {
        let desk = try Desk()
        let third = desk.scheduled("16:00"), first = desk.scheduled("14:00"), second = desk.scheduled("15:00"), clear = desk.scheduled("08:00")
        let drawer = desk.editor.add(Drawer(CGRect(x: 1400, y: 0, width: 100, height: 100)))
        desk.editor.transact("Move to") { _ = $0.move([third, first, second, clear], toBoardOwnedBy: drawer) }
        @MainActor func origin(_ id: ShapeID) -> CGPoint? { desk.editor.file.record(id)?.box?.origin }
        expectEqual(origin(first), CGPoint(x: 100, y: top(14)))
        expectEqual(origin(second), CGPoint(x: 100, y: top(14) + 140))
        expectEqual(origin(third), CGPoint(x: 100, y: top(14) + 280))
        expectEqual(origin(clear), CGPoint(x: 100, y: top(8)), "it lay clear")
        desk.editor.undo()
        expectEqual(desk.origin(second), CGPoint(x: 100, y: top(15)))
        expectEqual(desk.slot(second), "15:00-16:00")
    },
    test("What's made with a time around shapes taken onto its board keeps it, and they are their own size in there") {
        let desk = try Desk()
        _ = desk.scheduled("14:00")
        let chip = desk.scheduled("14:00")
        var crate = ShapeRecord(id: ShapeID(), Crate(CGRect(x: 0, y: 0, width: 100, height: 100)))
        crate[SlotProperty.self] = Slot("14:00-15:00")
        let id = try require(desk.editor.place(crate, taking: [chip]))
        expectEqual(desk.slot(id), "14:00-15:00")
        expectEqual(desk.origin(id)?.x, 446)
        expect(desk.editor.file.record(chip)?[SlotProperty.self] == nil)
    },
    test("The column is clear of everything on the board, and a copy put there with a time is laid the same way") {
        let desk = try Desk()
        let drawer = desk.editor.add(Drawer(CGRect(x: 1400, y: 0, width: 100, height: 100)))
        let inside = BoardID(owner: drawer)
        let there = ShapeRecord(id: ShapeID(), Chip(CGRect(x: 150, y: top(14) + 90, width: 200, height: 100)))
        desk.editor.transact(on: inside, "Add") { $0.insert(AnyShapeRecord(there)) }
        var copy = ShapeRecord(id: ShapeID(), Chip(CGRect(x: 100, y: top(14), width: 200, height: 100)))
        copy[SlotProperty.self] = Slot("14:00-15:00")
        desk.editor.transact(on: inside, "Paste") { $0.insert(AnyShapeRecord(copy)) }
        let pasted = desk.editor.file.record(copy.id)
        expect(pasted?[SlotProperty.self] == nil)
        expectEqual(pasted?.box?.origin, CGPoint(x: 100, y: top(14) + 230))
    },
])
