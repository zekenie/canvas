import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Colors
import CoreGraphics
import Find
import Formulas
import Geometry
import Queries
import Scheduling
import Selection
import SlashCommands
import Subboards
import TableOfContents
import TestKit
import Titles
import Types

// A subboard with a time, on a board with a day's hours: as long as its slot, saying what's on its board a line each. What the lines say is the table
// of contents' (TableOfContentsTests), and what gives a shape its time is Scheduling's; here, the card. The hours start at x 100, 78 points an hour.

private let size = CGSize(width: 900, height: 700)
private let three = [Slip("Webhook log", number: "#902", isWrong: true), Slip("Idempotency keys", number: "#377"), Slip("Sign payloads", number: "#1190")]

/// Where a card is drawn at the zoom now, in view points.
@MainActor private func drawn(_ id: ShapeID, in h: EditorHarness) throws -> CGRect {
    h.editor.camera.toView(try require(h.editor.shapeContext.frame(of: id)))
}

@MainActor private func spoken(_ id: ShapeID, in h: EditorHarness) throws -> String {
    try require(h.editor.accessibleDescription(of: id)?.value)
}

@MainActor private func only(_ planned: Planned, _ more: [any CanvasPlugin] = []) throws -> EditorHarness { try dayHarness([planned], more) }

/// How many pixels of a card differ from the card with nothing on its board, along its `line`th line, or its name's (nil): those `part` of the card covers.
@MainActor private func ink(_ h: EditorHarness, over bare: EditorHarness, _ id: ShapeID, line: Int?, from: CGFloat, to: CGFloat) throws -> Int {
    let card = try drawn(id, in: h), y = line.map { 33 + CGFloat($0) * 18 } ?? 8, tall: CGFloat = line == nil ? 22 : 18
    return changedPixels(renderBitmap(h.editor, size: size), renderBitmap(bare.editor, size: size),
                         in: CGRect(x: card.minX + from, y: card.minY + y, width: to - from, height: tall))
}

@MainActor let slotCardTests = Suite("A subboard with a time", [
    test("it's as long as its slot and as wide as the lane; its box keeps its own size, which it is again with no time, drawn as it always was, with no handles") {
        let p = Planned(title: "Reviews", slot: "09:00-10:30", slips: three), h = try only(p)
        expectEqual(h.editor.shapeContext.frame(of: p.id), CGRect(x: 100, y: 9 * 78 + 1, width: 340, height: 115))
        expectEqual(h.editor.document[p.id]?.box?.size, Subboard.defaultSize)
        h.editor.selection = p.id
        @MainActor func footHandle() -> AnyHashable? {
            h.editor.shapeContext.frame(of: p.id).flatMap { h.editor.handle(atViewPoint: h.editor.camera.toView(CGPoint(x: $0.midX, y: $0.maxY))) }
        }
        expect(footHandle() != nil, "a slot has an end to drag")
        h.editor.transact("Off") { $0.update(p.id) { $0[SlotProperty.self] = nil } }
        expectEqual(h.editor.shapeContext.frame(of: p.id)?.size, Subboard.defaultSize)
        expect(footHandle() == nil)
        expect(h.editor.titlePillRect(of: p.id) != nil)
        let never = try only(Planned(id: p.id, title: "Reviews", slips: three))
        never.editor.transact("There") { $0.translate([p.id], by: CGPoint(x: 0, y: 9 * 78 + 1)) }
        never.editor.selection = p.id
        for h in [h, never] { for _ in 0..<4 { _ = renderBitmap(h.editor, size: size) } }
        expectEqual(changedPixels(renderBitmap(h.editor, size: size), renderBitmap(never.editor, size: size), in: CGRect(origin: .zero, size: size)), 0)
    },
    test("its name, its times and a line for each thing, in the order they were put there; the last that fits says how many more, where its number was") {
        let p = Planned(title: "Reviews", slot: "09:00-10:15", slips: three), h = try only(p)
        let times = Slot("09:00-10:15")!.times()
        expectEqual(try spoken(p.id, in: h), "\(times). Webhook log, #902. Idempotency keys, #377. Sign payloads, #1190")
        let bare = try only(Planned(id: p.id, title: "Reviews", slot: "09:00-10:15"))
        for line in 0..<3 {
            expect(try ink(h, over: bare, p.id, line: line, from: 8, to: 30) > 20, "the mark of line \(line)")
            expect(try ink(h, over: bare, p.id, line: line, from: 35, to: 200) > 60, "the words of line \(line)")
            expect(try ink(h, over: bare, p.id, line: line, from: 280, to: 330) > 20, "the number of line \(line)")
        }
        // An hour holds two.
        let short = try only(Planned(id: p.id, title: "Reviews", slot: "09:00-10:00", slips: three))
        expectEqual(try spoken(p.id, in: short), "\(Slot("09:00-10:00")!.times()). Webhook log, #902. Idempotency keys, #377. 1 more")
        let two = try only(Planned(id: p.id, title: "Reviews", slot: "09:00-10:00", slips: Array(three.prefix(2))))
        expectEqual(try ink(short, over: two, p.id, line: 0, from: 0, to: 340), 0, "the lines above it are as they were")
        expectEqual(try ink(short, over: two, p.id, line: 1, from: 0, to: 200), 0)
        expect(try ink(short, over: two, p.id, line: 1, from: 260, to: 330) > 20, "'+1 more' for its number")
    },
    test("forty things: the lines that fit and how many more, and no line past the card") {
        let p = Planned(title: "Everything", slot: "09:00-10:30", slips: (1...40).map { Slip("Thing \($0)") }), h = try only(p)
        expectEqual(try spoken(p.id, in: h), "\(Slot("09:00-10:30")!.times()). Thing 1. Thing 2. Thing 3. Thing 4. 36 more")
        let bare = try only(Planned(id: p.id, title: "Everything", slot: "09:00-10:30"))
        let card = try drawn(p.id, in: h), foot = CGRect(x: card.minX, y: card.maxY - 5, width: card.width, height: 40)
        expectEqual(changedPixels(renderBitmap(h.editor, size: size), renderBitmap(bare.editor, size: size), in: foot), 0)
    },
    test("too short for a line it's one row: its name, how many and when it starts; three quarters of an hour is the least with a line") {
        for (slot, holdsLine) in [("09:00-09:15", false), ("09:00-09:30", false), ("09:00-09:45", true)] {
            let p = Planned(title: "Reviews", slot: slot, slips: three), h = try only(p)
            expectEqual(try spoken(p.id, in: h), "\(Slot(slot)!.times()). " + (holdsLine ? "Webhook log, #902. 2 more" : "3 shapes"), slot)
            let one = try only(Planned(id: p.id, title: "Reviews", slot: slot, slips: Array(three.prefix(1))))
            let card = try drawn(p.id, in: h), a = renderBitmap(h.editor, size: size), b = renderBitmap(one.editor, size: size)
            expect(changedPixels(a, b, in: card) > 10, "how many is said at \(slot)")
            expectEqual(changedPixels(a, b, in: CGRect(x: card.minX, y: card.minY, width: 180, height: card.height)), 0, "and its name stays where it was")
        }
    },
    test("with nothing on its board it says so, and with no name it says that, dimmed") {
        let p = Planned(slot: "09:00-10:00"), h = try only(p)
        expectEqual(try spoken(p.id, in: h), "\(Slot("09:00-10:00")!.times()). Empty")
        let named = try only(Planned(id: p.id, title: "Untitled Subboard", slot: "09:00-10:00"))
        let card = try drawn(p.id, in: h), row = CGRect(x: card.minX + 35, y: card.minY + 8, width: 150, height: 22)
        @MainActor func darkest(_ h: EditorHarness) -> Int {
            let drawn = renderBitmap(h.editor, size: size)
            var least = 255
            for y in stride(from: row.minY, to: row.maxY, by: 1) { for x in stride(from: row.minX, to: row.maxX, by: 1) { least = min(least, pixel(drawn, at: CGPoint(x: x, y: y))[0]) } }
            return least
        }
        expect(darkest(h) > darkest(named) + 40, "\(darkest(h)) against \(darkest(named))")
    },
    test("its pill is hidden while it has a time, whether it's named or not, and its name is on its card") {
        let named = Planned(title: "Reviews", slot: "09:00-10:00"), bare = Planned(slot: "11:00-12:00"), h = try dayHarness([named, bare])
        h.editor.selectedShapeIDs = [named.id, bare.id]
        expect(h.editor.titlePillRect(of: named.id) == nil)
        expect(h.editor.titlePillRect(of: bare.id) == nil)
        h.editor.transact("Off") { $0.update(named.id) { $0[SlotProperty.self] = nil } }
        expect(h.editor.titlePillRect(of: named.id) != nil)
    },
    test("typing its name, the field is on the card where its name is, clear of the slot above, and the name isn't drawn under it") {
        for (slot, middle) in [("09:00-10:00", 19), ("09:00-09:30", 18.5), ("09:00-09:15", 8.75)] as [(String, CGFloat)] {
            let p = Planned(title: "Reviews", slot: slot), h = try only(p), unnamed = try only(Planned(id: p.id, title: "Something else", slot: slot))
            for zoom in [1, 2] as [CGFloat] {
                h.zoom(to: zoom)
                h.editor.beginEditing(p.id)
                let row = try require(h.editor.editingFrame), card = try require(h.editor.shapeContext.frame(of: p.id))
                expect(abs(row.midY - card.minY - middle) < 0.01, "\(slot) at \(zoom): \(row.midY - card.minY)")
                expect(row.minX > card.minX && row.minX < card.minX + 35, "from the card's left end")
                if slot != "09:00-09:15" { expect(row.minY > card.minY && row.maxY < card.maxY, "in the card") }
                h.editor.endEditing()
            }
            h.zoom(to: 1)
            for h in [h, unnamed] { h.editor.beginEditing(p.id) }
            expectEqual(changedPixels(renderBitmap(h.editor, size: size), renderBitmap(unnamed.editor, size: size), in: try drawn(p.id, in: h)), 0, slot)
        }
    },
    test("a name longer than the lane is cut short of its times, and a line of its number; right to left, and in another script, they stay on their line") {
        let long = String(repeating: "Longer than a lane ", count: 6)
        let p = Planned(title: long, slot: "09:00-10:15", slips: [Slip("مراجعة طلبات السحب", number: "#7"), Slip("署名付きウェブフック", number: "#8"), Slip(long, number: "#9")])
        let h = try only(p), short = try only(Planned(id: p.id, title: "A", slot: "09:00-10:15", slips: p.slips.map { Slip("A", number: $0.number) }))
        for line in [nil, 0, 1, 2] as [Int?] {
            expect(try ink(h, over: short, p.id, line: line, from: 50, to: 200) > 60, "said")
            expectEqual(try ink(h, over: short, p.id, line: line, from: line == nil ? 256 : 318, to: 340), 0, "what's at the end is clear")
        }
        for h in [h, short] { expectEqual(try spoken(p.id, in: h).components(separatedBy: ". ").count, 4) }
    },
    test("what a line's mark means is heard, not only seen") {
        let p = Planned(title: "Reviews", slot: "09:00-10:00", slips: [Slip("Webhook log", isWrong: true)])
        expectEqual(try spoken(p.id, in: try only(p)), "\(Slot("09:00-10:00")!.times()). Webhook log, checks failed")
    },
    test("a line with no words says what it is") {
        let p = Planned(title: "Reviews", slot: "09:00-10:00", slips: [Slip("")])
        expectEqual(try spoken(p.id, in: try only(p)), "\(Slot("09:00-10:00")!.times()). Slip")
    },
    test("what's put on its board from outside is on the card the next frame, and nothing is laid out for a frame of the card as it was") {
        let p = Planned(title: "Reviews", slot: "09:00-10:15", slips: Array(three.prefix(1))), h = try only(p)
        let before = renderBitmap(h.editor, size: size), made = Subboard.slotCardsLaidOut
        _ = renderBitmap(h.editor, size: size)
        expectEqual(Subboard.slotCardsLaidOut, made)
        h.editor.fromOutside { h.editor.transact(on: BoardID(owner: p.id), "Draw") { $0.insert(AnyShapeRecord(ShapeRecord(Slip("Another")))) } }
        let after = renderBitmap(h.editor, size: size)
        expectEqual(Subboard.slotCardsLaidOut, made + 1)
        expect(changedPixels(before, after, in: try drawn(p.id, in: h)) > 60)
        expect(try spoken(p.id, in: h).contains("Another"))
        h.editor.camera = Camera(origin: CGPoint(x: 13, y: h.editor.camera.origin.y + 20), zoom: 1)
        _ = renderBitmap(h.editor, size: size)
        expectEqual(Subboard.slotCardsLaidOut, made + 1, "panned, it's the card it was")
    },
    test("its border, its symbol and its paper are its color's, in the light and the dark") {
        let p = Planned(title: "Reviews", slot: "09:00-10:00"), plain = try only(p)
        let green = try only(Planned(id: p.id, title: "Reviews", slot: "09:00-10:00", change: { $0[ColorProperty.self] = .named("green") }))
        let card = try drawn(p.id, in: plain)
        for dark in [false, true] {
            let a = renderBitmap(plain.editor, size: size, dark: dark), b = renderBitmap(green.editor, size: size, dark: dark)
            let border = CGPoint(x: card.midX, y: card.maxY - 1), paper = CGPoint(x: card.midX, y: card.maxY - 8)
            let was = pixel(a, at: border), now = pixel(b, at: border)
            expect(now[1] - now[2] > was[1] - was[2] + 60, "the border, dark \(dark): \(now) against \(was)")
            expect(pixel(a, at: paper) != pixel(b, at: paper), "the paper")
            expect(changedPixels(a, b, in: CGRect(x: card.minX + 11, y: card.minY + 10, width: 16, height: 18)) > 20, "the symbol")
        }
    },
    test("its values are along its foot where its lines leave room, and nowhere else: no part of it is where nothing is drawn") {
        let formulas: [any CanvasPlugin] = [QueriesPlugin(), FormulasPlugin(), TypeFormulasPlugin(), TypeFormulaElsewherePlugin()]
        for (slot, slips, holds) in [("09:00-10:30", [], true), ("09:00-10:30", three, false), ("09:00-11:00", three, true), ("09:00-09:30", [], false)] as [(String, [Slip], Bool)] {
            let p = Planned(title: "Reviews", slot: slot, slips: slips, change: { $0[FieldValuesProperty.self] = FieldValues(["files": .number(133)]) })
            let h = try only(p, formulas), bare = try only(Planned(id: p.id, title: "Reviews", slot: slot, slips: slips), formulas)
            h.editor.selection = p.id
            bare.editor.selection = p.id
            let card = try require(h.editor.shapeContext.frame(of: p.id)), strip = CGRect(x: card.minX, y: card.maxY - 32, width: card.width, height: 32)
            let parts = h.editor.shapeParts(of: p.id).filter { $0.title.hasPrefix("files") }
            let changed = changedPixels(renderBitmap(h.editor, size: size), renderBitmap(bare.editor, size: size), in: h.editor.camera.toView(strip))
            if holds {
                expect(changed > 60, "\(slot), \(slips.count)")
                expect(parts.count == 1 && parts.allSatisfy { strip.contains($0.rect) }, "\(slot): \(parts.map(\.rect)) in \(strip)")
            } else {
                expectEqual(changed, 0, "\(slot), \(slips.count)")
                expect(parts.isEmpty, "\(slot): \(parts.map(\.title))")
            }
        }
    },
    test("zoomed out, its name is said over it and nothing runs through it; a slot too short for that has bars for its name and its lines") {
        let hour = Planned(title: "Reviews", slot: "09:00-10:00", slips: three), short = Planned(title: "Reviews", slot: "11:00-11:45", slips: three)
        let h = try dayHarness([hour, short])
        let bare = try dayHarness([Planned(id: hour.id, title: "Reviews", slot: "09:00-10:00"), Planned(id: short.id, title: "Reviews", slot: "11:00-11:45")])
        for h in [h, bare] {
            h.editor.camera = Camera(origin: .zero, zoom: 0.2)
            for _ in 0..<3 { _ = renderBitmap(h.editor, size: size) }
        }
        expect(h.editor.titleCover(of: hour.id) != nil)
        expect(h.editor.titleCover(of: short.id) == nil)
        let a = renderBitmap(h.editor, size: size), b = renderBitmap(bare.editor, size: size)
        expectEqual(changedPixels(a, b, in: try drawn(hour.id, in: h)), 0, "its lines are left out")
        expect(changedPixels(a, b, in: try drawn(short.id, in: h)) > 5, "a line's bar")
    },
    test("Find finds its name once, ringed on its card where it's drawn, and tinted over it zoomed out; with no time, in its pill") {
        let p = Planned(title: "Reviews", slot: "09:00-10:00", slips: three), h = try only(p, [FindPlugin(), TitleFindPlugin(), SubboardFindPlugin()])
        let find = try require(h.editor.find)
        @MainActor func search() throws -> CGRect {
            if !find.isActive { find.open() }
            find.query = "review"
            while find.isIndexing { h.scheduler.advance(by: .zero) }
            _ = try awaitResult { await find.settled() }
            expectEqual(find.texts(of: p.id), ["Reviews"])
            let rects = find.rects(of: try require(find.currentHit?.hit), in: p.id)
            expectEqual(rects.count, 1)
            return try require(rects.first)
        }
        let card = try require(h.editor.shapeContext.frame(of: p.id)), ring = try search()
        expect(card.contains(ring) && abs(ring.minX - card.minX - 30) < 0.01 && abs(ring.midY - card.minY - 19) < 0.5 && ring.width > 50 && ring.width < 90, "\(ring) in \(card)")
        h.zoom(to: 0.3)
        _ = try search()
        let cover = h.editor.camera.toView(try require(h.editor.titleCover(of: p.id)?.rect)), whole = try drawn(p.id, in: h)
        let tinted = renderBitmap(h.editor, size: size)
        find.close()
        let plain = renderBitmap(h.editor, size: size)
        expect(changedPixels(tinted, plain, in: cover) > 100, "tinted where it's said")
        expectEqual(changedPixels(tinted, plain, in: CGRect(x: whole.minX, y: whole.minY, width: 20, height: whole.height)), 0, "and the card isn't")
        h.zoom(to: 1)
        h.editor.transact("Off") { $0.update(p.id) { $0[SlotProperty.self] = nil } }
        expectEqual(try search(), h.editor.titlePillRect(of: p.id))
    },
    test("Create Subboard for shapes with times has their time, from when the first starts to when the last ends, and lies there; one step") {
        let early = Planned(title: "A", slot: "10:00-10:30"), late = Planned(title: "B", slot: "11:00-12:15"), loose = Planned(title: "C", x: 520)
        let h = try dayHarness([early, late, loose], [SubboardSlashPlugin()])
        @MainActor func create(_ ids: [ShapeID]) throws -> ShapeRecord<Subboard> {
            expect(h.editor.slashCommands?.run("create-subboard", for: .selection(ids), with: SlashArguments([])) ?? false)
            h.editor.endEditing()
            return try require(h.editor.selection.flatMap { h.editor.document[$0] }?.typed(as: Subboard.self))
        }
        h.editor.undoHistory.seal()
        let before = h.file
        // The loose one lies far above them.
        let made = try create([early.id, late.id, loose.id])
        expectEqual(made[SlotProperty.self], Slot("10:00-12:15"))
        expectEqual(h.editor.shapeContext.frame(of: made.id), CGRect(x: 100, y: 781, width: 340, height: 2.25 * 78 - 2))
        expectEqual(made.props.frame.size, Subboard.defaultSize)
        expectEqual(Set(h.file[BoardID(owner: made.id)].shapes.map(\.id)), [early.id, late.id, loose.id])
        expectEqual(h.editor.undoHistory.undoName, "Create Subboard")
        h.editor.undo()
        expectEqual(h.file, before)
        // Those with no time make one with none.
        expect(try create([loose.id])[SlotProperty.self] == nil)
    },
])
