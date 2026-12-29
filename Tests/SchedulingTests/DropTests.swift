import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Scheduling
import Selection
import TestKit

@MainActor let dropTests = Suite("Dropping on the hours", [
    test("A shape dropped on the hours takes the quarter hour nearest the pointer, an hour long, in the lane, in the drag's one step") {
        let desk = try Desk()
        let chip = desk.chip()
        let before = desk.editor.document
        desk.drag([chip], to: CGPoint(x: 130, y: top(14) + 3))
        expectEqual(desk.slot(chip), "14:00-15:00")
        expectEqual(desk.frame(chip), CGRect(x: 100, y: top(14), width: 340, height: 76))
        expectEqual(desk.editor.undoHistory.undoName, "Move")
        let after = desk.editor.document
        desk.editor.undo()
        expectEqual(desk.editor.document, before, "one step")
        desk.editor.redo()
        expectEqual(desk.editor.document, after)
    },
    test("Dropped at a meeting's time it goes beside it, and another beside that") {
        let desk = try Desk()
        let first = desk.chip(), second = desk.chip(at: CGPoint(x: 600, y: 900))
        desk.drag([first], to: CGPoint(x: 100, y: top(10.5)))
        expectEqual(desk.slot(first), "10:30-11:30")
        expectEqual(desk.origin(first), CGPoint(x: 446, y: top(10.5)))
        desk.drag([second], to: CGPoint(x: 250, y: top(10.75)))
        expectEqual(desk.slot(second), "10:45-11:45")
        expectEqual(desk.origin(second), CGPoint(x: 792, y: top(10.75)))
        // Taking the first off puts the second where it was.
        desk.drag([first], to: CGPoint(x: 900, y: top(16)))
        expect(desk.slot(first) == nil)
        expectEqual(desk.origin(second)?.x, 446)
    },
    test("Dropped off the lane it has no time, and its own size again") {
        let desk = try Desk()
        let chip = desk.scheduled("14:00")
        desk.drag([chip], to: CGPoint(x: 600, y: top(14)))
        expect(desk.slot(chip) == nil)
        expectEqual(desk.frame(chip), CGRect(x: 600, y: top(14), width: 200, height: 100))
        desk.editor.undo()
        expectEqual(desk.slot(chip), "14:00-15:00")
        expectEqual(desk.frame(chip).size, CGSize(width: 340, height: 76))
    },
    test("Given a size with no time, one whose size is its own takes it, and one that works its size out keeps it; with a time, the size is a time") {
        let desk = try Desk(), registry = desk.editor.registry, context = desk.editor.shapeContext
        let was = CGRect(x: 600, y: 700, width: 240, height: 160), given = CGRect(x: 600, y: 700, width: 300, height: 90)
        let crate = desk.editor.add(Crate(was)), chip = desk.chip()
        @MainActor func sized(_ id: ShapeID) -> AnyShapeRecord { registry.sized(desk.editor.document[id]!, to: given, giving: .both, in: context) }
        expectEqual(sized(crate).box, given)
        expectEqual(sized(chip), desk.editor.document[chip])
        desk.editor.selection = crate
        desk.editor.scheduling(run: "schedule", "14:00", on: [crate])
        expectEqual(desk.frame(crate).size, CGSize(width: 340, height: 76))
        var longer = desk.frame(crate)
        longer.size.height += 39
        let half = registry.sized(desk.editor.document[crate]!, to: longer, giving: .both, in: desk.editor.shapeContext)
        expectEqual(half[SlotProperty.self], Slot("14:00-15:30"))
        expectEqual(half.box?.size, was.size, "and its own size waits for when it has none")
    },
    test("A time it has keeps its length as it moves, and a drag above the first hour starts at it") {
        let desk = try Desk()
        let chip = desk.scheduled("14:00-14:30")
        desk.drag([chip], to: CGPoint(x: 100, y: top(15.5)))
        expectEqual(desk.slot(chip), "15:30-16:00")
        desk.drag([chip], to: CGPoint(x: 100, y: top(8) - 15))
        expectEqual(desk.slot(chip), "08:00-08:30")
        desk.drag([chip], to: CGPoint(x: 100, y: top(8) - 60))
        expect(desk.slot(chip) == nil, "well above the hours is off them")
    },
    test("Escape puts it back as it was, with no step") {
        let desk = try Desk()
        let chip = desk.chip()
        let before = desk.editor.document, steps = desk.editor.undoHistory.undoName
        desk.drag([chip], to: CGPoint(x: 100, y: top(14)), release: false)
        desk.h.escape()
        desk.h.release()
        expectEqual(desk.editor.document, before)
        expectEqual(desk.editor.undoHistory.undoName, steps)
    },
    test("Several dragged at once each take the slot they lie at") {
        let desk = try Desk()
        let first = desk.chip(), second = desk.chip(at: CGPoint(x: 600, y: 900))
        desk.drag([first, second], to: CGPoint(x: 100, y: top(13)))
        expectEqual(desk.slot(first), "13:00-14:00")
        expectEqual(desk.slot(second), "15:30-16:30")
        desk.editor.undo()
        expect(desk.slot(first) == nil && desk.slot(second) == nil, "one step")
    },
    test("A drag somewhere else on the board gives nothing a time") {
        let desk = try Desk()
        let chip = desk.chip()
        desk.drag([chip], to: CGPoint(x: 900, y: top(14)))
        expect(desk.slot(chip) == nil)
        expectEqual(desk.origin(chip), CGPoint(x: 900, y: top(14)))
    },
    test("A move that isn't a drag leaves a shape's time to where it lands, and gives none to one without") {
        let desk = try Desk()
        let slotted = desk.scheduled("14:00"), free = desk.chip()
        desk.editor.transact("Move") { $0.translate([slotted], by: CGPoint(x: 0, y: 78)) }
        expectEqual(desk.slot(slotted), "15:00-16:00")
        desk.editor.transact("Move") { $0.translate([free], by: CGPoint(x: -500, y: 0)) }
        expect(desk.slot(free) == nil)
    },
    test("Moved to a board with no hours it has no time") {
        let desk = try Desk()
        let chip = desk.scheduled("14:00")
        let drawer = desk.editor.add(Drawer(CGRect(x: 1400, y: 0, width: 100, height: 100)))
        desk.editor.transact("Move to") { _ = $0.move([chip], toBoardOwnedBy: drawer) }
        let moved = desk.editor.file.record(chip)
        expect(desk.editor.document[chip] == nil, "it left the day")
        expect(moved != nil && moved?[SlotProperty.self] == nil)
        desk.editor.undo()
        expectEqual(desk.slot(chip), "14:00-15:00")
    },
    test("One put on the hours by a copy takes the time it's put at, and one put elsewhere none") {
        let desk = try Desk()
        let chip = desk.scheduled("14:00")
        @MainActor func paste(at origin: CGPoint) -> ShapeID {
            var props = desk.editor.document[chip]!.typed(as: Chip.self)!.props
            props.frame.origin = origin
            var copy = ShapeRecord(id: ShapeID(), props)
            copy[SlotProperty.self] = Slot("14:00-15:00")
            desk.editor.transact("Paste") { $0.insert(AnyShapeRecord(copy)) }
            return copy.id
        }
        expectEqual(desk.slot(paste(at: CGPoint(x: 100, y: top(16)))), "16:00-17:00")
        expect(desk.slot(paste(at: CGPoint(x: 900, y: 0))) == nil)
    },
    test("A read-only shape stays where it is, with the time it has") {
        let desk = try Desk()
        let chip = desk.editor.add(Chip(CGRect(x: 600, y: 700, width: 123, height: 100)))
        desk.drag([chip], to: CGPoint(x: 100, y: top(14)))
        expect(desk.slot(chip) == nil)
        expectEqual(desk.origin(chip), CGPoint(x: 600, y: 700))
    },
    test("While it's over the hours the slot it would take is drawn, and nowhere else") {
        let desk = try Desk()
        let chip = desk.chip()
        // A point of the lane well clear of the chip being dragged.
        @MainActor func pixels() -> NSBitmapImageRep { renderBitmap(desk.editor, size: CGSize(width: 1000, height: 1400)) }
        let plain = pixels().colorAt(x: 110, y: Int(top(14)) + 70)
        desk.drag([chip], to: CGPoint(x: 200, y: top(14)), release: false)
        let dragged = pixels()
        expect(dragged.colorAt(x: 110, y: Int(top(14)) + 70) != plain, "washed where it would lie")
        expect(desk.slot(chip) == nil, "nothing is written while it's dragged")
        desk.h.drag(to: CGPoint(x: 800, y: 300))
        expectEqual(pixels().colorAt(x: 110, y: Int(top(14)) + 70), plain)
        desk.h.release()
    },
    test("A pair dragged off the hours keeps no time, neither held on them by where the other was dragged to") {
        let desk = try Desk()
        let first = desk.scheduled("14:00"), second = desk.scheduled("14:00")
        expectEqual(desk.origin(second)?.x, 446)
        desk.drag([first, second], to: CGPoint(x: 900, y: top(14)))
        expect(desk.slot(first) == nil && desk.slot(second) == nil, "\(desk.slot(first) ?? "none"), \(desk.slot(second) ?? "none")")
        expectEqual(desk.origin(first), CGPoint(x: 900, y: top(14)))
    },
    test("A pair dragged along the hours keeps its times") {
        let desk = try Desk()
        let first = desk.scheduled("14:00"), second = desk.scheduled("14:00")
        desk.drag([first, second], to: CGPoint(x: 100, y: top(15)))
        expectEqual(desk.slot(first), "15:00-16:00")
        expectEqual(desk.slot(second), "15:00-16:00")
        expectEqual(desk.origin(second)?.x, 446)
    },
    test("A pair pasted side by side keeps its times on the hours, and has none off them") {
        let desk = try Desk()
        @MainActor func paste(at x: CGFloat) -> [ShapeID] {
            let copies = [0, 346].map { offset in
                var copy = ShapeRecord(id: ShapeID(), Chip(CGRect(origin: CGPoint(x: x + CGFloat(offset), y: top(14)), size: Chip.size)))
                copy[SlotProperty.self] = Slot("14:00-15:00")
                return AnyShapeRecord(copy)
            }
            desk.editor.transact("Paste") { transaction in for copy in copies { transaction.insert(copy) } }
            return copies.map(\.id)
        }
        expectEqual(paste(at: 900).map(desk.slot), [nil, nil])
        expectEqual(paste(at: 100).map(desk.slot), ["14:00-15:00", "14:00-15:00"])
    },
    test("A shape with no time dragged off the hours takes none from a scheduled one dragged along on its right") {
        let desk = try Desk()
        let slotted = desk.scheduled("14:00"), free = desk.chip(at: CGPoint(x: -500, y: top(14)))
        desk.drag([free, slotted], to: CGPoint(x: 500, y: top(14)))
        expect(desk.slot(free) == nil, desk.slot(free) ?? "")
        expect(desk.slot(slotted) == nil, desk.slot(slotted) ?? "")
    },
    test("Two dragged on side by side are outlined side by side, and both take a time") {
        let desk = try Desk()
        let first = desk.chip(), second = desk.chip(at: CGPoint(x: 946, y: 700))
        @MainActor func wash() -> NSColor? { renderBitmap(desk.editor, size: CGSize(width: 1000, height: 1400)).colorAt(x: 720, y: Int(top(14)) + 70) }
        let plain = wash()
        desk.drag([first, second], to: CGPoint(x: 100, y: top(14)), release: false)
        expect(wash() != plain, "the second's slot, beside the first's")
        desk.h.release()
        expectEqual(desk.slot(first), "14:00-15:00")
        expectEqual(desk.slot(second), "14:00-15:00")
        expectEqual(desk.origin(second)?.x, 446)
    },
])
