import Canvas
import CoreGraphics
import Foundation
import Scheduling
import TestKit

@MainActor let slotTests = Suite("Slots", [
    test("A slot is read and written as its times, and refuses what isn't one") {
        let slot = Slot("10:30-11:30")
        expectEqual(slot, Slot(start: 630, minutes: 60))
        expectEqual(slot?.text, "10:30-11:30")
        expectEqual(Slot("23:00-24:00")?.end, 1440)
        for wrong in ["", "10:30", "10:30-", "11:30-10:30", "10:30-10:30", "10:60-11:00", "1:30-2:30", "10:30-24:01", "10:30-11:30-12:30", "aa:bb-cc:dd"] {
            expect(Slot(wrong) == nil, "\(wrong) isn't a slot")
        }
    },
    test("A slot stays within its day, whatever it's given") {
        expectEqual(Slot(start: -30, minutes: 60), Slot(start: 0, end: 30))
        expectEqual(Slot(start: 1430, minutes: 60), Slot(start: 1430, end: 1440))
        expectEqual(Slot(start: 600, minutes: 0).minutes, 1)
        expectEqual(Slot.starting(at: 1439, minutes: 60), Slot(start: 1380, end: 1440))
        expectEqual(Slot.starting(at: -200), Slot(start: 0, end: 60))
        expectEqual(Slot.starting(at: 607.4), Slot(start: 600, end: 660))
        expectEqual(Slot.starting(at: 607.6), Slot(start: 615, end: 675))
    },
    test("What is put at a time goes right of all that is there already") {
        let hours = Hours(origin: CGPoint(x: 100, y: 0), shown: 8...18, taken: [.init(slot: Slot("10:00-11:00")!, maxX: 440), .init(slot: Slot("12:00-13:00")!, maxX: 440)])
        expectEqual(hours.frame(of: Slot("11:00-12:00")!), CGRect(x: 100, y: 11 * 78 + 1, width: 340, height: 76))
        expectEqual(hours.frame(of: Slot("10:30-11:30")!, beside: []).minX, 446)
        expectEqual(hours.frame(of: Slot("10:30-11:30")!, beside: [.init(slot: Slot("11:15-11:45")!, maxX: 786)]).minX, 792)
        expectEqual(hours.frame(of: Slot("11:00-12:00")!, beside: []).minX, 100)
    },
    test("Shapes at one time go side by side, in the order they lie, and stay as they were put") {
        let hours = Hours(origin: CGPoint(x: 100, y: 0), shown: 8...18, taken: [.init(slot: Slot("10:00-11:00")!, maxX: 440)])
        let a = ShapeID(), b = ShapeID(), c = ShapeID()
        let places = hours.places(of: [.init(id: a, slot: Slot("10:30-11:30")!, x: 600), .init(id: b, slot: Slot("10:30-11:00")!, x: 500), .init(id: c, slot: Slot("11:30-12:00")!, x: 0)])
        expectEqual(places[b]?.x, 446)
        expectEqual(places[a]?.x, 792)
        expectEqual(places[c], CGPoint(x: 100, y: 11.5 * 78 + 1))
        expectEqual(hours.places(of: [.init(id: a, slot: Slot("10:30-11:30")!, x: 792), .init(id: b, slot: Slot("10:30-11:00")!, x: 446)])[a]?.x, 792)
    },
])
