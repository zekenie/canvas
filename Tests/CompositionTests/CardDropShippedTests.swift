import AppKit
import Arrows
import Calendars
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Frames
import Geometry
import GitHub
import LanguageModels
import Locking
import Mentions
import Moving
import References
import Scheduling
import Selection
import ShippedTesting
import StickyNotes
import Subboards
import TestKit
import Titles

// Dragging onto a card, as shipped: whatever is let go over a subboard or a meeting goes on its board, arrows among it too, and
// comes back out beside it.

private let monday = CivilDay("2026-12-28")!

/// Today's file, a meeting on it from two to three.
@MainActor private func today() throws -> CalendarDesk {
    var zone = Calendar(identifier: .gregorian)
    zone.timeZone = .gmt
    let start = monday.start(in: zone).addingTimeInterval(14 * 3600)
    return try CalendarDesk("Today", [CalendarEvent(key: EventKey("webhooks"), calendar: CalendarName(id: "w", title: "Work", color: "#1BADF8"), title: "Webhooks design",
                                                    start: start, end: start.addingTimeInterval(3600))])
}

/// A board with a card on it to drop onto, and room left of it to drag from.
@MainActor struct CardDesk {
    let h: EditorHarness
    let card: ShapeID
    var editor: CanvasEditor { h.editor }
    /// On the card, clear of its title.
    var onCard: CGPoint { let box = editor.document[card]!.box!; return CGPoint(x: box.maxX - 20, y: box.maxY - 12) }

    static func subboard() throws -> CardDesk {
        let h = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, model: ScriptedLanguageModel()) }
        h.editor.viewportDidResize(to: CGSize(width: 4000, height: 3000))
        let card = h.editor.add(Subboard(frame: CGRect(x: 2600, y: 200, width: 240, height: 160)), title: "Plans")
        return CardDesk(h: h, card: card)
    }

    static func meeting() throws -> CardDesk {
        let desk = try today()
        desk.editor.viewportDidResize(to: CGSize(width: 4000, height: 3000))
        desk.editor.camera = Camera(origin: CGPoint(x: -2600, y: 0), zoom: 1)
        let card = try require(desk.editor.document.shapes.first { $0.kind == MeetingCard.kind }).id
        return CardDesk(h: desk.h, card: card)
    }

    static let all: [(name: String, make: @MainActor () throws -> CardDesk)] = [("a subboard", subboard), ("a meeting", meeting)]

    /// A place to put things to drag, well left of the card.
    var origin: CGPoint { CGPoint(x: editor.document[card]!.box!.minX - 2400, y: 200) }

    func inside() -> [AnyShapeRecord] { h.file[BoardID(owner: card)].shapes.map { $0 } }

    /// The selection dragged by the middle of `grip` to the card and let go; what was lit as it was.
    @discardableResult
    func drop(_ ids: [ShapeID], by grip: ShapeID? = nil, at point: CGPoint? = nil, holding keys: Modifiers = []) -> ShapeID? {
        editor.selectedShapeIDs = ids
        let from = point ?? { let box = editor.shapeContext.frame(of: editor.document[grip ?? ids[0]]!)!; return CGPoint(x: box.midX, y: box.midY) }()
        h.hold(keys)
        h.press(at: h.view(from))
        h.drag(to: h.view(CGPoint(x: from.x + 40, y: from.y + 30)))
        h.drag(to: h.view(onCard))
        let lit = editor.dropTargetID
        h.release()
        h.hold([])
        h.wait(400)
        return lit
    }

    @discardableResult
    func add(_ record: AnyShapeRecord) -> ShapeID {
        editor.transact { $0.insert(record) }
        editor.undoHistory.seal()
        return record.id
    }

    func note(_ text: String, _ x: CGFloat, _ y: CGFloat) -> ShapeID {
        add(AnyShapeRecord(ShapeRecord(StickyNote(frame: CGRect(x: origin.x + x, y: origin.y + y, width: 200, height: 200), text: MentionText(plain: text)))))
    }

    func arrow(_ from: ArrowTerminal, _ to: ArrowTerminal) -> ShapeID { add(AnyShapeRecord(ShapeRecord(Arrow(start: from, end: to)))) }
}

@MainActor let cardDropShippedTests = Suite("Dropping onto cards, as shipped", [
    test("every kind a tool places goes onto a subboard and onto a meeting; one step that undo takes back whole and redo makes again; the card selected") {
        for (name, make) in CardDesk.all {
            let desk = try make(), registry = desk.editor.registry
            let kinds = registry.kinds.filter { registry.placement(for: $0)?.shape(at: .zero).box != nil }
            expect(kinds.contains(StickyNote.kind) && kinds.contains(Frame.kind) && kinds.contains(Subboard.kind) && kinds.contains("table") && kinds.contains("data-type") && kinds.contains(PullRequestCard.kind), "\(kinds)")
            for kind in kinds {
                let id = desk.add(registry.placement(for: kind)!.shape(at: desk.origin))
                let before = desk.h.file, was = desk.inside().count
                expectEqual(desk.drop([id]), desk.card, "\(kind) over \(name)")
                let after = desk.h.file
                expectEqual(desk.inside().count, was + 1, "\(kind) on \(name)")
                expectEqual(desk.inside().last?.id, id)
                expectEqual(desk.editor.board, .root)
                expectEqual(desk.editor.selectedShapeIDs, [desk.card])
                expectEqual(desk.editor.undoHistory.undoName, "Move")
                desk.editor.undo()
                expectEqual(desk.h.file, before, "\(kind) back off \(name)")
                desk.editor.redo()
                expectEqual(desk.h.file, after, "\(kind) on \(name) again")
            }
            // Each clear of the last.
            let frames = desk.inside().compactMap { desk.editor.frame(inFile: $0.id) }
            for (index, frame) in frames.enumerated() {
                for other in frames[(index + 1)...] { expect(!frame.intersects(other), "\(frame) and \(other) on \(name)") }
            }
        }
    },
    test("a pull request, a frame with what it holds, and a subboard with its board, together with a locked note that stays") {
        for (name, make) in CardDesk.all {
            let desk = try make(), at = desk.origin
            let pull = desk.add(AnyShapeRecord(ShapeRecord(PullRequestCard(frame: CGRect(origin: at, size: CGSize(width: 300, height: 120)), pull: PullName("acme/shop#431")))))
            let frame = desk.add(AnyShapeRecord(ShapeRecord(Frame(frame: CGRect(x: at.x, y: at.y + 300, width: 500, height: 400)))))
            let held = desk.note("In the frame", 50, 350), locked = desk.note("Stays", 700, 0), sub = desk.add(AnyShapeRecord(ShapeRecord(Subboard(frame: CGRect(x: at.x + 700, y: at.y + 300, width: 240, height: 160)))))
            let deep = AnyShapeRecord(ShapeRecord(StickyNote(frame: CGRect(x: 0, y: 0, width: 200, height: 200), text: "Deep")))
            desk.editor.transact { transaction in
                transaction.setContainer(held, to: frame)
                transaction.insert(deep, on: BoardID(owner: sub))
                transaction.update(locked) { $0[LockedProperty.self] = true }
            }
            desk.editor.undoHistory.seal()
            let before = desk.h.file
            expectEqual(desk.drop([pull, frame, sub, locked], by: pull), desk.card, name)
            let inside = desk.h.file[BoardID(owner: desk.card)]
            expect([pull, frame, held, sub].allSatisfy { inside[$0] != nil }, name)
            expectEqual(inside.container(of: held, containingKinds: desk.editor.registry.containingKinds), frame)
            expectEqual(desk.h.file[BoardID(owner: sub)].shapes.map(\.id), [deep.id])
            expectEqual(desk.editor.document[locked]?.box?.origin, CGPoint(x: at.x + 700, y: at.y))
            desk.editor.undo()
            expectEqual(desk.h.file, before)
        }
    },
    test("an arrow between two dropped goes with them, dragged or not; one bound to nothing goes as it lay, and alone; one from what stays is kept through a pill, as Move To keeps it") {
        let desk = try CardDesk.subboard()
        let a = desk.note("A", 0, 0), b = desk.note("B", 500, 0), stays = desk.note("Stays", 0, 600)
        func bound(_ id: ShapeID) -> ArrowTerminal { .bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false)) }
        let between = desk.arrow(bound(a), bound(b))
        let from = CGPoint(x: desk.origin.x + 100, y: desk.origin.y + 300), to = CGPoint(x: desk.origin.x + 400, y: desk.origin.y + 380)
        let free = desk.arrow(.free(from), .free(to)), crossing = desk.arrow(bound(a), bound(stays))
        let before = desk.h.file
        expectEqual(desk.drop([a, b, free, crossing], by: b), desk.card)
        let inside = desk.h.file[BoardID(owner: desk.card)]
        expect([a, b, between, free].allSatisfy { inside[$0] != nil })
        let moved = try require(inside[free]?.typed(as: Arrow.self)?.props), corner = try require(inside[a]?.box?.origin)
        let by = corner - desk.origin
        expectEqual(moved.start, .free(from + by))
        expectEqual(moved.end, .free(to + by))
        expectEqual(inside[between]?.typed(as: Arrow.self)?.props.start.binding?.shapeID, a)
        let kept = try require(inside[crossing]?.typed(as: Arrow.self)?.props, "it goes with its start")
        let pill = try require(kept.end.binding?.shapeID)
        expect(pill != stays && inside[pill]?.kind == Reference.kind)
        desk.editor.undo()
        expectEqual(desk.h.file, before)

        // By its line, clear of its handles.
        expectEqual(desk.drop([free], at: CGPoint(x: from.x * 0.75 + to.x * 0.25, y: from.y * 0.75 + to.y * 0.25)), desk.card, "alone")
        expectEqual(desk.inside().map(\.id), [free])
        desk.editor.undo()
        expectEqual(desk.h.file, before)
        // Alone, what holds it stays, so there is nothing to take.
        let along = desk.arrow(bound(stays), .free(CGPoint(x: desk.origin.x + 700, y: desk.origin.y + 700)))
        expectEqual(desk.drop([along], at: CGPoint(x: desk.origin.x + 325, y: desk.origin.y + 700)), nil)
        expect(desk.h.file != before, "laid down where it was let go")
        expectEqual(desk.inside().count, 0)
    },
    test("with ⌥ held the copies go, and the originals stay as they were") {
        for (name, make) in CardDesk.all {
            let desk = try make(), note = desk.note("A", 0, 0)
            let before = desk.h.file
            expectEqual(desk.drop([note], holding: .option), desk.card, name)
            expectEqual(desk.editor.document[note]?.box?.origin, desk.origin)
            expectEqual(desk.inside().filter { $0.kind == StickyNote.kind }.count, 1)
            expectEqual(desk.editor.selectedShapeIDs, [desk.card])
            desk.editor.undo()
            expectEqual(desk.h.file, before, name)
        }
    },
    test("one at a time onto a board that has been opened and left, they go on in rows, however far past the view it was left with") {
        let desk = try CardDesk.subboard()
        desk.editor.viewportDidResize(to: CGSize(width: 1400, height: 900))
        desk.editor.showBoard(BoardID(owner: desk.card))
        desk.editor.showBoard(.root)
        desk.editor.viewportDidResize(to: CGSize(width: 4000, height: 3000))
        desk.editor.camera = Camera(origin: .zero, zoom: 1)
        let notes = (0..<10).map { desk.note("\($0)", CGFloat($0 % 5) * 240, CGFloat($0 / 5) * 240) }
        for note in notes { expectEqual(desk.drop([note]), desk.card) }
        let frames = notes.compactMap { desk.editor.frame(inFile: $0) }
        expectEqual(frames.count, 10)
        for (one, next) in zip(frames, frames.dropFirst()) {
            expect(next.minY == one.minY ? next.minX == one.maxX + 40 : next.minY == one.maxY + 40 && next.minX == frames[0].minX, "\(one) then \(next)")
        }
    },
    test("a pull request planned for a time goes onto a meeting, its time left behind; and back to the day by Move To, it's right of the meeting, clear of the hours") {
        let desk = try CardDesk.meeting(), day = desk.editor.rootName
        let hours = desk.editor.boardArea(of: .root), box = try require(desk.editor.document[desk.card]?.box)
        let pull = desk.add(AnyShapeRecord(ShapeRecord(PullRequestCard(frame: CGRect(origin: desk.origin, size: CGSize(width: 300, height: 120)), pull: PullName("acme/shop#431")))))
        desk.editor.selectedShapeIDs = [pull]
        // Laid on the hours at ten, by hand.
        let grip = CGPoint(x: desk.origin.x + 120, y: desk.origin.y + 80)
        desk.h.press(at: desk.h.view(grip))
        desk.h.drag(to: desk.h.view(CGPoint(x: grip.x + 50, y: grip.y)))
        desk.h.drag(to: desk.h.view(CGPoint(x: box.midX, y: box.minY - 4 * HourScale.hour)))
        desk.h.release()
        desk.h.wait(400)
        expect(desk.editor.document[pull]?[SlotProperty.self] != nil, "planned")
        expectEqual(desk.drop([pull]), desk.card)
        expectEqual(desk.inside().last?.id, pull)
        expectEqual(desk.inside().last?[SlotProperty.self], nil)

        desk.editor.showBoard(BoardID(owner: desk.card))
        desk.editor.selectedShapeIDs = [pull]
        let frame = try require(desk.editor.frame(inFile: pull))
        let menu = try require(desk.h.secondaryClick(at: desk.h.view(CGPoint(x: frame.midX, y: frame.maxY - 10))))
        let place = try require(menu.item(withTitle: "Move To")?.submenu?.items.map(\.title).last)
        expect(day.isEmpty || place == day, place)
        try menu.choose("Move To", place)
        let landed = try require(desk.editor.document[pull]?.box)
        expect(landed.minX > box.maxX && landed.minX < box.maxX + 200, "\(landed) beside \(box)")
        expectClose(landed.midY, box.midY, within: 1)
        expectEqual(desk.editor.document[pull]?[SlotProperty.self], nil, "\(hours)")
        expectEqual(desk.editor.selectedShapeIDs, [pull])
    },
    test("a card locked while something is held over it goes out, and what's let go isn't put on it") {
        let desk = try CardDesk.subboard(), note = desk.note("A", 0, 0)
        desk.h.press(at: CGPoint(x: desk.origin.x + 100, y: desk.origin.y + 100))
        desk.h.drag(to: desk.h.view(desk.onCard))
        expectEqual(desk.editor.dropTargetID, desk.card)
        desk.editor.transact { $0.update(desk.card) { $0[LockedProperty.self] = true } }
        desk.h.drag(to: desk.h.view(desk.onCard + CGPoint(x: -3, y: -3)))
        expectEqual(desk.editor.dropTargetID, nil)
        desk.h.release()
        desk.h.wait(400)
        expectEqual(desk.editor.file.board(containing: note), .root)
    },
    test("a card locked, or moved off, under a still pointer goes out there and then, and what's let go is laid down; one only renamed stays lit and takes it") {
        for change in ["locked", "moved", "renamed"] {
            let isTaken = change == "renamed"
            let desk = try CardDesk.subboard(), note = desk.note("A", 0, 0)
            desk.h.press(at: CGPoint(x: desk.origin.x + 100, y: desk.origin.y + 100))
            desk.h.drag(to: desk.h.view(desk.onCard))
            expectEqual(desk.editor.dropTargetID, desk.card)
            desk.editor.transact {
                $0.update(desk.card) {
                    if change == "locked" { $0[LockedProperty.self] = true } else if isTaken { $0[TitleProperty.self] = "Later" } else { $0.box?.origin.y += 600 }
                }
            }
            expectEqual(desk.editor.dropTargetID, isTaken ? desk.card : nil, change)
            desk.h.release()
            desk.h.wait(400)
            expectEqual(desk.editor.file.board(containing: note), isTaken ? BoardID(owner: desk.card) : .root, change)
            expectEqual(desk.editor.dropTargetID, nil)
            if !isTaken { expect(desk.editor.document[note]!.box!.minX > desk.origin.x + 1000, "where it was let go") }
        }
    },
    test("the light goes out as an agent locks something in what is dragged, the pointer still, and nothing goes in") {
        let desk = try CardDesk.subboard(), note = desk.note("A", 50, 50)
        let frame = desk.add(AnyShapeRecord(ShapeRecord(Frame(frame: CGRect(x: desk.origin.x, y: desk.origin.y, width: 400, height: 300)))))
        desk.editor.transact { $0.setContainer(note, to: frame) }
        desk.editor.undoHistory.seal()
        // By its edge, unselected, so it is no handle that is pressed.
        desk.h.press(at: desk.h.view(CGPoint(x: desk.origin.x, y: desk.origin.y + 80)))
        desk.h.drag(to: desk.h.view(desk.onCard))
        expectEqual(desk.editor.dropTargetID, desk.card)
        desk.editor.transact {
            $0.byAgent = true
            $0.update(note) { $0[LockedProperty.self] = true }
        }
        expectEqual(desk.editor.dropTargetID, nil)
        desk.h.release()
        desk.h.wait(400)
        for id in [note, frame] { expectEqual(desk.editor.file.board(containing: id), .root) }
    },
    test("a frame of half hour cards goes onto a card with its cards clear of each other in it, and it holds them") {
        let desk = try CardDesk.meeting()
        desk.editor.turn(GitHubKit.self, on: true)
        let hours = try require(desk.editor.hours(on: .root))
        let pulls = [(431, "09:00-09:30"), (447, "09:30-10:00"), (452, "10:00-10:30")].map { number, time in
            var record = AnyShapeRecord(ShapeRecord(PullRequestCard(frame: CGRect(origin: hours.frame(of: Slot(time)!, beside: []).origin, size: CGSize(width: 340, height: 76)),
                                                                    pull: PullName("acme/shop#\(number)")!)))
            record[SlotProperty.self] = Slot(time)
            return desk.add(record)
        }
        let around = CGRect(x: hours.lane.minX - 40, y: hours.y(ofMinute: 8 * 60 + 45), width: 420, height: 2 * HourScale.hour)
        let frame = desk.add(AnyShapeRecord(ShapeRecord(Frame(frame: around))))
        desk.editor.transact { $0.setContainer(pulls, to: frame) }
        desk.editor.undoHistory.seal()
        let before = desk.h.file
        // By its edge, unselected, so it is no handle that is pressed.
        expectEqual(desk.drop([], at: CGPoint(x: around.minX, y: around.midY)), desk.card)
        let boxes = try pulls.map { try require(desk.editor.frame(inFile: $0)) }, held = try require(desk.editor.frame(inFile: frame))
        for id in pulls { expectEqual(desk.editor.file.record(id)?.container, frame) }
        for (one, next) in zip(boxes, boxes.dropFirst()) { expect(one.maxY <= next.minY, "\(one) over \(next)") }
        for box in boxes { expect(held.contains(box), "\(box) in \(held)") }
        desk.editor.undo()
        expectEqual(desk.h.file, before)
    },
    test("a card hanging over the foot of its frame lies clear under the one above it once both have lost their times, however the frame is brought there") {
        for isCopied in [false, true] {
            let desk = try CardDesk.meeting()
            let hours = try require(desk.editor.hours(on: .root))
            let blocks = ["09:00-09:30", "09:30-10:30"].map { time in
                var record = ShapeRecord(Subboard(frame: CGRect(origin: hours.frame(of: Slot(time)!, beside: []).origin, size: Subboard.defaultSize)))
                record[SlotProperty.self] = Slot(time)
                return desk.add(AnyShapeRecord(record))
            }
            // An hour and a half, from a quarter to nine: the second hangs over by a quarter.
            let around = CGRect(x: hours.lane.minX - 40, y: hours.y(ofMinute: 8 * 60 + 45), width: 440, height: 1.5 * HourScale.hour)
            let frame = desk.add(AnyShapeRecord(ShapeRecord(Frame(frame: around))))
            desk.editor.transact { $0.setContainer(blocks, to: frame) }
            desk.editor.undoHistory.seal()
            expectEqual(desk.drop([], at: CGPoint(x: around.minX, y: around.midY), holding: isCopied ? .option : []), desk.card)
            let held = try require(desk.inside().last { $0.kind == Frame.kind }), there = desk.inside().filter { $0.container == held.id }
            expectEqual(there.count, 2)
            let boxes = try there.map { try require(desk.editor.frame(inFile: $0.id)) }.sorted { $0.minY < $1.minY }, outer = try require(desk.editor.frame(inFile: held.id))
            expect(boxes[0].maxY <= boxes[1].minY, "\(boxes)")
            for box in boxes { expect(outer.contains(box), "\(box) in \(outer)") }
        }
    },
    test("an agent that moves a card to the hours while something else is dragged gives it no time") {
        let desk = try CardDesk.meeting(), hours = try require(desk.editor.hours(on: .root))
        let sub = desk.add(AnyShapeRecord(ShapeRecord(Subboard(frame: CGRect(origin: desk.origin, size: Subboard.defaultSize))))), note = desk.note("A", 0, 400)
        desk.editor.selectedShapeIDs = [note]
        desk.h.press(at: desk.h.view(CGPoint(x: desk.origin.x + 100, y: desk.origin.y + 500)))
        desk.h.drag(to: desk.h.view(CGPoint(x: desk.origin.x + 200, y: desk.origin.y + 500)))
        desk.editor.transact {
            $0.byAgent = true
            $0.update(sub) { $0.box?.origin = CGPoint(x: hours.lane.minX, y: hours.y(ofMinute: 16 * 60)) }
        }
        desk.h.release()
        desk.h.wait(400)
        expectEqual(desk.editor.document[sub]?[SlotProperty.self], nil)
    },
    test("a pill dropped onto a card with an arrow selected that stays is put there, no service read before it has the change") {
        let desk = try CardDesk.subboard()
        let notes = [desk.note("A", 0, 0), desk.note("C", 400, 0), desk.note("B", 0, 400), desk.note("D", 400, 400)]
        func end(_ id: ShapeID) -> ArrowTerminal { .bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false)) }
        _ = desk.arrow(end(notes[0]), end(notes[1]))
        let other = desk.arrow(end(notes[2]), end(notes[3]))
        _ = renderBitmap(desk.editor, size: CGSize(width: 800, height: 600))
        desk.drop([notes[1]])
        let pill = try require(desk.editor.document.shapes.first { $0.kind == Reference.kind }).id
        desk.editor.transact { $0.delete([notes[0]]) }
        desk.editor.undoHistory.seal()
        desk.drop([pill, other], by: pill)
        expectEqual(desk.editor.file.board(containing: pill), BoardID(owner: desk.card))
        expectEqual(desk.editor.file.board(containing: other), .root)
    },
    test("a pull request's card and a week's day take nothing: they're laid over it") {
        let desk = try CardDesk.subboard()
        let at = CGPoint(x: 1800, y: 1000)
        let pull = desk.add(AnyShapeRecord(ShapeRecord(PullRequestCard(frame: CGRect(origin: at, size: CGSize(width: 300, height: 120)), pull: PullName("acme/shop#431")))))
        let note = desk.note("A", 0, 0)
        desk.h.press(at: CGPoint(x: desk.origin.x + 100, y: desk.origin.y + 100))
        desk.h.drag(to: CGPoint(x: at.x + 150, y: at.y + 60))
        expectEqual(desk.editor.dropTargetID, nil)
        desk.h.escape()
        desk.h.release()
        expect(desk.editor.document[note] != nil && desk.h.file[BoardID(owner: pull)].shapes.isEmpty)
        for kind in desk.editor.registry.boardOwningKinds {
            expectEqual(!desk.editor.registry.contributions(to: DropTakingKinds.self, for: kind).isEmpty, [Subboard.kind, MeetingCard.kind].contains(kind), "\(kind)")
        }
    },
])
