import Adornments
import AppKit
import Boards
import Calendars
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import Draw
import Find
import Foundation
import Geometry
import Mentions
import Publishing
import Scheduling
import Selection
import TableOfContents
import TestKit
import Titles
import Validation

private let people = [
    EventPerson(name: "Theo", answer: .declined), EventPerson(name: "Priya", answer: .going, isOrganizer: true), EventPerson(name: "Zed", answer: .going),
    EventPerson(name: "Lena", answer: .maybe),
]

@MainActor private func pixels(_ h: EditorHarness, dark: Bool = false) -> NSBitmapImageRep { renderBitmap(h.editor, size: CGSize(width: 1000, height: 800), scale: 1, dark: dark) }

@MainActor let meetingCardTests = Suite("A meeting's card", [
    test("it says its title, its times in the calendar's hours, and where it is once that's known") {
        let desk = CalendarDesk(), card = desk.meeting("Webhooks design", "14:00-15:00", frame: CGRect(x: 100, y: 100, width: 340, height: 76)) { $0.place = "Room 4" }
        desk.day([card])
        let h = try desk.harness()
        let title = try require(h.place(of: "Webhooks design", on: card.id)), place = try require(h.place(of: "Room 4", on: card.id))
        expect(title.minX > 105 && title.minY > 100 && place.minY > title.maxY && place.maxY < 176, "\(title) \(place)")
        expectEqual(h.editor.accessibleDescription(of: card.id)?.value, "Room 4")
        h.editor.transact(on: BoardID(owner: card.id)) { $0.insert(box(CGRect(x: 460, y: 0, width: 200, height: 200))) }
        expectEqual(h.editor.accessibleDescription(of: card.id)?.value, "Room 4. 1 shape", "and what's on its board besides its details")
        h.editor.undo()
        desk.events = [:]
        expectEqual(h.editor.accessibleDescription(of: card.id)?.value, nil)
        expectEqual(h.editor.registry.label(of: MeetingCard.kind).name, "Meeting")
    },
    test("where text read on its own names a meeting, it says its name: its day is a fact about it") {
        let desk = CalendarDesk()
        let card = desk.meeting("Planning", "10:00-11:00")
        desk.day([card])
        let h = try desk.harness()
        let appearance = h.editor.registry.mentionResolution(of: card.id) { h.editor.file.record($0) }.appearance
        expectEqual(appearance?.name(by: .headline), "Planning")
        expect(appearance?.ownDetail != nil, "the picker still finds it by its day")
    },

    test("VoiceOver hears when, how many people and whether it's over; that it moved, and from when; and what became of one that's off the calendar") {
        let desk = CalendarDesk()
        let cards = [
            desk.meeting("Webhooks design", "14:00-15:00") { $0.people = people },
            desk.meeting("Standup", "09:30-10:00") { $0.people = [people[1]] },
            desk.meeting("Running", "12:30-13:30"),
            desk.meeting("Moved up", "16:00-17:00", was: "2026-12-28 15:00-16:00"),
            desk.meeting("From Tuesday", "17:00-18:00", was: "2026-12-29 14:00-15:00"),
            desk.meeting("Longer", "18:00-19:30", was: "2026-12-28 18:00-19:00"),
            desk.meeting("Hiring sync", "15:00-16:00", off: .cancelled, known: false),
            desk.meeting("Budget review", "11:00-12:00", off: .moved(to: Week.monday + 7), known: false),
            desk.meeting("On call", nil),
        ]
        desk.day(cards)
        let h = try desk.harness(), said = cards.map { h.editor.accessibleDescription(of: $0.id)?.label ?? "" }
        expectEqual(said, [
            "Webhooks design, Meeting, 2:00 to 3:00, 4 people", "Standup, Meeting, 9:30 to 10:00, 1 person, over", "Running, Meeting, 12:30 to 1:30",
            "Moved up, Meeting, 4:00 to 5:00, was 3:00", "From Tuesday, Meeting, 5:00 to 6:00, was Tue 2:00", "Longer, Meeting, 6:00 to 7:30, was 6:00 – 7:00",
            "Hiring sync, Meeting, 3:00 to 4:00, cancelled", "Budget review, Meeting, 11:00 to 12:00, moved to Mon 4 Jan", "On call, Meeting, All day",
        ])
    },
    test("a short one is a line with its times after the title, a tall one has them under it, and neither draws outside itself") {
        let desk = CalendarDesk()
        let short = desk.meeting("Standup", "09:30-09:50", frame: CGRect(x: 100, y: 100, width: 340, height: 24))
        let tall = desk.meeting("Planning", "10:00-11:00", frame: CGRect(x: 100, y: 200, width: 340, height: 76)) { $0.place = "Room 4" }
        let narrow = desk.meeting("Interview with somebody whose name is long", "10:00-11:00", frame: CGRect(x: 500, y: 200, width: 109, height: 76))
        desk.day([short, tall, narrow])
        let h = try desk.harness()
        for card in [short, tall, narrow] {
            let words = card.id == short.id ? "Standup" : card.id == tall.id ? "Planning" : "Interview"
            let title = try require(h.place(of: words, on: card.id), words)
            let frame = try h.frame(of: card.id)
            expect(frame.contains(title), "\(title) in \(frame)")
        }
        expect(!h.shows("name is long", on: narrow.id), "what's cut off isn't shown anywhere")
        expect(try require(h.place(of: "Room 4", on: tall.id)).minY > 240)
        expect(!h.shows("Room 4", on: short.id))
    },
    test("it's in its calendar's color, stronger down its left edge; over, nearly the canvas's; and off the calendar, gray") {
        let desk = CalendarDesk(), frames = (0..<3).map { CGRect(x: 100, y: 100 + CGFloat($0) * 100, width: 340, height: 76) }
        desk.day([desk.meeting("Ahead", "14:00-15:00", frame: frames[0]), desk.meeting("Over", "10:00-11:00", frame: frames[1]),
                  desk.meeting("Off", "15:00-16:00", off: .cancelled, frame: frames[2], known: false)])
        let h = try desk.harness()
        for dark in [false, true] {
            let rep = pixels(h, dark: dark)
            @MainActor func color(_ index: Int, _ x: CGFloat) -> [Int] { pixel(rep, at: CGPoint(x: frames[index].minX + x, y: frames[index].midY + 20)) }
            func strength(_ color: [Int]) -> Int { (color.prefix(3).max() ?? 0) - (color.prefix(3).min() ?? 0) }
            let ahead = strength(color(0, 200)), over = strength(color(1, 200))
            expect(strength(color(0, 2)) > ahead + 60, "the edge, dark: \(dark)")
            expect(ahead > over + 5, "\(ahead) \(over), dark: \(dark)")
            expect(strength(color(2, 200)) < 8, "\(color(2, 200)), dark: \(dark)")
        }
    },
    test("a picture of its board is at its right once something of anybody's is on it, and never for its details alone") {
        let desk = CalendarDesk(), frame = CGRect(x: 100, y: 100, width: 340, height: 76)
        let bare = desk.meeting("Bare", "14:00-15:00", frame: frame), used = desk.meeting("Used", "15:00-16:00", frame: frame.offsetBy(dx: 0, dy: 100), on: [box(CGRect(x: 460, y: 0, width: 200, height: 200))])
        desk.day([bare, used])
        let h = try desk.harness()
        @MainActor func differs() -> Bool {
            let rep = pixels(h)
            return pixel(rep, at: CGPoint(x: 330, y: 115)) != pixel(rep, at: CGPoint(x: 330, y: 215))
        }
        expect(differs())
        h.editor.transact(on: BoardID(owner: bare.id)) { $0.insert(box(CGRect(x: 460, y: 0, width: 200, height: 200))) }
        expect(!differs(), "and at once when something is put there")
    },
    test("the picture gives way to the words: narrower beside a title that needs the room, and none where it would cut what became of a meeting") {
        let there = [box(CGRect(x: 460, y: 0, width: 200, height: 200))], tall = CGRect(x: 100, y: 100, width: 340, height: 57), half = CGRect(x: 100, y: 300, width: 167, height: 76)
        /// The card with something on its board, and the same with nothing there.
        @MainActor func both(_ name: String, _ frame: CGRect, off: MeetingOff? = nil) throws -> (with: NSBitmapImageRep, without: NSBitmapImageRep) {
            let made = try [there, []].map { on in
                let desk = CalendarDesk()
                desk.day([desk.meeting(name, "15:00-15:45", off: off, frame: frame, on: on, known: off == nil)])
                return pixels(try desk.harness())
            }
            return (made[0], made[1])
        }
        // 202 points of title, where a picture of its whole width leaves 194.
        let title = try both("Payments sync with Finance", tall), words = CGRect(x: 114, y: 105, width: 204, height: 24)
        expectEqual(changedPixels(title.with, title.without, in: words), 0, "the title is whole")
        expect(changedPixels(title.with, title.without, in: CGRect(x: 330, y: 105, width: 105, height: 47)) > 500, "with a picture beside it")
        // A line of title: the picture is under what became of it, which has the card's width. Two, and there's no room for both.
        let moved = MeetingOff.moved(to: Week.monday + 9)
        let one = try both("Budget", half, off: moved)
        expectEqual(changedPixels(one.with, one.without, in: CGRect(x: 114, y: 328, width: 145, height: 18)), 0)
        expect(changedPixels(one.with, one.without, in: CGRect(x: 230, y: 347, width: 35, height: 24)) > 50, "its picture is in the corner")
        let two = try both("Webhook retries: design review", half, off: moved)
        let dot = CGRect(x: half.maxX - 10, y: half.maxY - 10, width: 8, height: 8)
        expect(changedPixels(two.with, two.without, in: dot) > 10, "a dot says something is there")
        expectEqual(changedPixels(two.with, two.without, in: CGRect(x: half.minX, y: half.minY, width: half.width, height: dot.minY - half.minY)), 0)
        // As wide as it was where nothing needs the room.
        let short = try both("Sync", tall)
        expect(changedPixels(short.with, short.without, in: CGRect(x: 318, y: 105, width: 8, height: 47)) > 100)
    },
    test("at any size, whatever a card says with nothing on its board it says with something there") {
        let sizes = [340.0, 167, 109, 81].flatMap { width in [15.0, 30, 45, 60, 90, 120].map { CGSize(width: width, height: $0 / 60 * HourScale.hour - 2) } }
        var frames: [CGRect] = [], at = CGPoint(x: 20, y: 20)
        for size in sizes {
            if let last = frames.last, last.width != size.width { at = CGPoint(x: last.maxX + 20, y: 20) }
            frames.append(CGRect(origin: at, size: size))
            at.y += size.height + 20
        }
        /// A card of each size, all saying one thing, with something on their boards or nothing.
        @MainActor func drawn(_ name: String, _ times: String, was: String?, _ off: MeetingOff?, at place: String? = nil, holding: Bool) throws -> NSBitmapImageRep {
            let desk = CalendarDesk()
            desk.day(frames.indices.map { i in
                let day = Week.monday + i
                return desk.meeting(name, times, day: day, was: was.map { "\(day.text) \($0)" }, off: off, frame: frames[i],
                                    on: holding ? [box(CGRect(x: 460, y: 0, width: 200, height: 200))] : [], known: off == nil) { $0.place = place }
            })
            return pixels(try desk.harness())
        }
        // What's said to its end is told by a card that says something else there: where that shows with nothing on the board, it does with something.
        var told = 0, pictured = 0
        @MainActor func check(_ what: String, _ draw: (_ other: Bool, _ holding: Bool) throws -> NSBitmapImageRep) throws {
            let bare = try (draw(false, false), draw(true, false)), held = try (draw(false, true), draw(true, true))
            for frame in frames {
                pictured += changedPixels(bare.0, held.0, in: frame) > 0 ? 1 : 0
                guard changedPixels(bare.0, bare.1, in: frame) > 0 else { continue }
                told += 1
                expect(changedPixels(held.0, held.1, in: frame) > 0, "\(what), \(frame.size)")
            }
        }
        for name in ["Budget", "Weekly design review", "Payments sync with Finance", "Webhook retries: design review"] {
            try check("\(name)'s title") { other, holding in try drawn(other ? name.dropLast() + "m" : name, "15:00-15:45", was: nil, nil, holding: holding) }
            try check("\(name)'s times") { other, holding in try drawn(name, other ? "15:00-15:48" : "15:00-15:45", was: nil, nil, holding: holding) }
            try check("when \(name) was") { other, holding in try drawn(name, "15:00-15:45", was: other ? "14:08-15:00" : "14:00-15:00", nil, holding: holding) }
            try check("where \(name) is") { other, holding in
                try drawn(name, "15:00-15:45", was: nil, nil, at: other ? "Room 8" : "Room 4", holding: holding)
            }
            try check("\(name) moved") { other, holding in try drawn(name, "15:00-15:45", was: nil, .moved(to: Week.monday + (other ? 40 : 9)), holding: holding) }
            try check("\(name) cancelled") { other, holding in try drawn(name, "15:00-15:45", was: nil, other ? .moved(to: Week.monday + 9) : .cancelled, holding: holding) }
        }
        expect(told > 150 && pictured > 150, "\(told) told, \(pictured) with a picture, of \(24 * frames.count)")
        // A title with no room for all of it either way loses no more of it.
        let long = "Quarterly roadmap planning with Finance, Operations and the whole of Support"
        let bare = try drawn(long, "15:00-15:45", was: nil, nil, holding: false), held = try drawn(long, "15:00-15:45", was: nil, nil, holding: true)
        // All but the biggest, where it's whole over more lines beside a picture. One of two hours has its picture under three lines of title.
        for frame in frames where frame.width < 190 || frame.height < 60 {
            // Less the end, which words leave clear and a dot may be in.
            let title = CGRect(x: frame.minX, y: frame.minY, width: frame.width - 10, height: frame.height > 126 ? 65 : 28)
            expectEqual(changedPixels(bare, held, in: title), 0, "\(frame.size)")
        }
    },
    test("it has no pill over it, two of one name are nothing to warn of, and its title is the calendar's to write") {
        let desk = CalendarDesk(), cards = [desk.meeting("1:1", "14:00-15:00"), desk.meeting("1:1", "15:00-16:00")]
        desk.day(cards)
        let h = try desk.harness()
        for card in cards {
            expect(h.pill(of: card.id) == nil)
            expectEqual(h.editor.validation?.result(for: card.id)?.issues ?? [], [])
            expect(h.editor.isReadOnly(card.id))
        }
        expect(h.editor.registry.titleIsDerived(MeetingCard.kind))
    },
    test("nothing makes one: no tool, no kind that turns into one, no line of canvas draw") {
        let h = try CalendarDesk().harness(), kinds = [MeetingCard.kind, MeetingDetails.kind, DayCard.kind]
        for kind in kinds {
            expectEqual(h.editor.registry.placement(for: kind) == nil, true, "\(kind)")
            var refused = false
            do { _ = try Rehearsal(of: h.editor, program: "canvas").run("\(kind) \"Mine\"") } catch { refused = true }
            expect(refused, "\(kind)")
        }
        expect(!h.editor.registry.tools.contains { ["meeting", "day"].contains($0.label.lowercased()) })
    },
    test("Find has its title and its place, a mention its name and day, a list its calendar's color, and anything can be joined to it") {
        let desk = CalendarDesk(), card = desk.meeting("Webhooks design", "14:00-15:00") { $0.place = "Room 4" }
        desk.day([card])
        let h = try desk.harness()
        expect(h.editor.findWords("webhooks", on: card.id) != nil && h.editor.findWords("room 4", on: card.id) != nil)
        let found = try require(h.editor.mentions?.candidates(matching: "webhooks", in: AnyMentionable.self, for: nil).matches.first)
        expectEqual(found.id, card.id)
        expect(!h.editor.registry.isMentionable(MeetingDetails.kind) && !h.editor.registry.canBePublic(MeetingDetails.kind), "its details are no second one to pick")
        for kind in [MeetingCard.kind, MeetingDetails.kind, DayCard.kind] { expect(h.editor.registry.joinsAnything(kind), "\(kind)") }
        expectEqual(h.editor.tint(of: card)?.usingColorSpace(.sRGB).map { [$0.redComponent, $0.greenComponent, $0.blueComponent].map { Int(($0 * 255).rounded()) } }, [0x1B, 0xAD, 0xF8])
    },
    test("the table of contents has a day's meetings with when each begins, their boards under them, and never the details") {
        let desk = CalendarDesk()
        desk.day([desk.meeting("Standup", "09:30-10:00"), desk.meeting("On call", nil)])
        let h = try desk.harness(), contents = try require(h.editor.tableOfContents)
        let rows = contents.entries.map { "\($0.label?.title ?? "?") \($0.label?.badge ?? "-")" }.sorted()
        expectEqual(rows, ["On call -", "Standup 9:30"])
        for entry in contents.entries {
            expectEqual(entry.nestedBoard, BoardID(owner: entry.id))
            expectEqual(contents.outline(of: BoardID(owner: entry.id)).count, 0)
        }
    },
    test("a frame lays nothing out again, wherever the view goes, and a new title does once") {
        let desk = CalendarDesk(), card = desk.meeting("Webhooks design", "14:00-15:00", frame: CGRect(x: 100, y: 100, width: 340, height: 76))
        desk.day([card])
        let h = try desk.harness()
        _ = pixels(h)
        let before = CardSheets.laidOut
        for step in 1...3 {
            h.editor.camera = Camera(fitting: CGRect(x: CGFloat(step) * 5, y: 0, width: 1000, height: 800), in: CGSize(width: 1000, height: 800), inset: 0, maxZoom: 1)
            _ = pixels(h)
        }
        expectEqual(CardSheets.laidOut, before)
        desk.events[card.id]?.place = "Room 9, the one by the stairs"
        _ = pixels(h)
        expectEqual(CardSheets.laidOut, before + 1)
    },
    test("a card too short for a second line has all of it on one, so nothing is drawn over its title") {
        // The title's middle in a card with a line of words under it: the top and half a line.
        let underTheTop: CGFloat = 18.5
        for minutes in [30, 40, 45, 60] {
            let frame = CGRect(x: 100, y: 100, width: 340, height: CGFloat(minutes) / 60 * 78 - 2)
            @MainActor func card(_ was: String?, _ off: MeetingOff?) throws -> (title: CGRect, rep: NSBitmapImageRep) {
                let desk = CalendarDesk(), card = desk.meeting("Webhooks design", "14:00-15:00", was: was, off: off, frame: frame, known: off == nil)
                desk.day([card])
                let h = try desk.harness()
                return (try require(h.place(of: "Webhooks design", on: card.id)), pixels(h))
            }
            let unmoved = try card(nil, nil), moved = try card("2026-12-28 13:00-14:00", nil), off = try card(nil, .cancelled)
            for (name, one) in [("unmoved", unmoved), ("moved", moved), ("off", off)] {
                let stacked = frame.height > 50.5, title = one.title
                expect(abs(title.midY - (stacked ? frame.minY + underTheTop : frame.midY)) < 1, "\(minutes) \(name): \(title)")
                // Its time, or what became of it: after the title, or under it.
                let words = stacked ? CGRect(x: title.minX, y: title.maxY + 2, width: 100, height: frame.maxY - title.maxY - 8)
                    : CGRect(x: title.maxX + 8, y: title.minY, width: 90, height: title.height)
                let paper = pixel(one.rep, at: CGPoint(x: frame.maxX - 4, y: frame.midY))
                let inked = stride(from: words.minX, to: words.maxX, by: 1).contains { x in
                    stride(from: words.minY, to: words.maxY, by: 1).contains { pixel(one.rep, at: CGPoint(x: x, y: $0)) != paper }
                }
                expect(inked, "\(minutes) \(name) says when")
            }
            expectEqual(changedPixels(unmoved.rep, moved.rep, in: unmoved.title), 0, "\(minutes): over the title")
        }
    },
    test("Find highlights words that run right to left, on a card and on its details") {
        for title in ["פגישת צוות", "اجتماع الفريق"] {
            let desk = CalendarDesk(), card = desk.meeting(title, "14:00-15:00", frame: CGRect(x: 100, y: 100, width: 340, height: 76))
            desk.day([card])
            let h = try desk.harness(), word = String(title.split(separator: " ")[1])
            let place = try require(h.place(of: word, on: card.id), word)
            expect(try h.frame(of: card.id).contains(place) && place.width > 10, "\(place)")
            h.editor.openBoard(of: card.id)
            let details = try require(h.editor.document.shapes.first)
            expect(h.shows(word, on: details.id), word)
        }
    },
])

@MainActor let dayCardTests = Suite("A day's card", [
    test("its name is in the pill over it: today's blue, a day that's over quieter, a day ahead as any title is") {
        let desk = CalendarDesk()
        desk.now = Week.at(Week.monday + 1, "13:00")
        desk.week([:])
        let h = try desk.harness(), pills = try (0..<3).map { try require(h.pill(of: CalendarID.day(Week.monday + $0))) }
        expectEqual(pills.map(\.text), ["Mon 28 Dec", "Tue 29 Dec", "Wed 30 Dec"])
        expectEqual(pills.map { $0.tint != nil }, [true, true, false])
        expect(pills[0].tint != pills[1].tint)
    },
    test("VoiceOver hears how many meetings it has, leaving out those off the calendar, and whether it's today or over") {
        let desk = CalendarDesk()
        desk.now = Week.at(Week.monday + 1, "13:00")
        desk.week([0: [desk.meeting("Standup", "09:30-10:00"), desk.meeting("Planning", "10:00-11:00"), desk.meeting("Hiring", "15:00-16:00", off: .cancelled)],
                   1: [desk.meeting("1:1", "14:00-15:00", day: Week.monday + 1)]])
        let h = try desk.harness()
        expectEqual((0..<3).map { h.editor.accessibleDescription(of: CalendarID.day(Week.monday + $0))?.label },
                    ["Mon 28 Dec, Day, 2 meetings, over", "Tue 29 Dec, Day, 1 meeting, today", "Wed 30 Dec, Day, no meetings"])
    },
    test("its meetings are at their hours, in their colors, and what else is on its board shows beside them") {
        let desk = CalendarDesk(), days = [Week.monday, Week.monday + 1]
        desk.week([0: [desk.meeting("Early", "09:00-10:00")], 1: [desk.meeting("Late", "16:00-17:00", day: days[1]), box(CGRect(x: 480, y: 800, width: 196, height: 184))]])
        let h = try desk.harness(), rep = pixels(h)
        let first = try h.frame(of: CalendarID.day(days[0])), second = try h.frame(of: CalendarID.day(days[1]))
        /// Where a card's column at `x` isn't its paper, from its top.
        @MainActor func marked(_ frame: CGRect, _ x: CGFloat) -> [CGFloat] {
            let paper = pixel(rep, at: CGPoint(x: frame.minX + 60, y: frame.maxY - 6))
            return stride(from: CGFloat(8), to: frame.height - 8, by: 1).filter { y in pixel(rep, at: CGPoint(x: frame.minX + x, y: frame.minY + y)) != paper }
        }
        let early = marked(first, 100), late = marked(second, 100)
        expect((early.max() ?? 0) < (late.min() ?? 0), "\(early) \(late)")
        expectEqual(marked(first, 145).isEmpty, false, "a meeting is as wide as the card with nothing beside it")
        expect((marked(second, 135).max() ?? 999) < (late.min() ?? 0), "and the box is beside the hours it's at: \(marked(second, 135))")
    },
    test("a day with nothing on it is its paper and its edge, today's in blue and wider") {
        let desk = CalendarDesk()
        desk.week([:])
        let h = try desk.harness(), rep = pixels(h)
        let today = try h.frame(of: CalendarID.day(Week.monday)), next = try h.frame(of: CalendarID.day(Week.monday + 1))
        let paper = pixel(rep, at: CGPoint(x: next.midX, y: next.midY))
        for x in stride(from: next.minX + 8, to: next.maxX - 8, by: 6) {
            for y in stride(from: next.minY + 8, to: next.maxY - 8, by: 6) { expectEqual(pixel(rep, at: CGPoint(x: x, y: y)), paper) }
        }
        let edge = pixel(rep, at: CGPoint(x: today.minX + 1, y: today.midY)), other = pixel(rep, at: CGPoint(x: next.minX + 1, y: next.midY))
        expect(edge[2] > edge[0] + 100, "\(edge)")
        expect(abs(other[2] - other[0]) < 30, "\(other)")
    },
    test("what's planned at a meeting's time, or at another plan's, stands beside it in its hours") {
        /// Which columns of Monday's card aren't its paper, partway down the hour from 2:00.
        @MainActor func columns(_ shapes: (CalendarDesk) -> [AnyShapeRecord]) throws -> [Int] {
            let desk = CalendarDesk()
            desk.week([0: shapes(desk)])
            let h = try desk.harness(), rep = pixels(h), frame = try h.frame(of: CalendarID.day(Week.monday))
            let paper = pixel(rep, at: CGPoint(x: frame.midX, y: frame.maxY - 6))
            return (4..<Int(frame.width) - 4).filter { pixel(rep, at: CGPoint(x: frame.minX + CGFloat($0), y: frame.minY + 219)) != paper }
        }
        // Where Scheduling puts them: a lane each, side by side.
        @MainActor func plan(_ column: CGFloat) -> AnyShapeRecord {
            box(CGRect(x: DayLayout.origin.x + column * 346, y: 14 * 78 + 1, width: 340, height: 76), slot: "14:00-15:00")
        }
        let two = try columns { [$0.meeting("Standup", "14:00-15:00"), $0.meeting("Planning", "14:00-15:00")] }
        expect(two.count > 100 && zip(two, two.dropFirst()).contains { $1 > $0 + 1 }, "two columns: \(two)")
        expectEqual(try columns { [$0.meeting("Standup", "14:00-15:00"), plan(1)] }, two)
        expectEqual(try columns { _ in [plan(0), plan(1)] }, two)
    },
    test("a day's name is clear of every other day, however far out the view is, a Sunday's under a Saturday and a week's under another") {
        let desk = CalendarDesk()
        desk.week([:], of: 3)
        let h = try desk.harness(), days = (0..<21).map { CalendarID.day(Week.monday + $0) }
        var named = 0
        for percent in 20...150 {
            h.editor.camera = Camera(origin: .zero, zoom: CGFloat(percent) / 100)
            for day in days {
                guard let pill = h.editor.adornmentFrames(of: day).first?.rect else { continue }
                named += 1
                for other in days where other != day { expect(try !pill.intersects(h.frame(of: other)), "\(percent)%: \(day) on \(other)") }
            }
        }
        expect(named > 21 * 100, "they have names from far out: \(named)")
    },
    test("the weekdays of a row show the same hours under as many bars, so a time is at one height across them") {
        let desk = CalendarDesk(), tuesday = Week.monday + 1
        desk.week([0: [desk.meeting("Review", "17:00-18:00")],
                   1: [desk.meeting("Sync", "17:00-18:00", day: tuesday), desk.meeting("Dinner", "19:00-20:00", day: tuesday),
                       desk.meeting("Offsite", nil, day: tuesday), desk.meeting("On call", nil, day: tuesday)]])
        let h = try desk.harness()
        /// How far down a day's card the hours' first block begins: the first row under the bars that isn't paper.
        @MainActor func first(_ offset: Int, under bars: CGFloat) throws -> CGFloat {
            let rep = pixels(h), frame = try h.frame(of: CalendarID.day(Week.monday + offset))
            let paper = pixel(rep, at: CGPoint(x: frame.midX, y: frame.maxY - 6))
            return try require(stride(from: bars, to: frame.height - 8, by: 1).first { pixel(rep, at: CGPoint(x: frame.minX + 40, y: frame.minY + $0)) != paper })
        }
        expectEqual(try first(0, under: 50), try first(1, under: 50))

        // What leaves the row's hours as they are lays out its own day's card again, and no other.
        _ = pixels(h)
        var before = CardSheets.laidOut
        h.editor.transact(on: BoardID(owner: CalendarID.day(Week.monday + 2))) { $0.insert(box(CGRect(x: 106, y: 780, width: 340, height: 76), slot: "10:00-11:00")) }
        _ = pixels(h)
        expectEqual(CardSheets.laidOut, before + 1)
        // What stretches them does every weekday's, and neither of the weekend's.
        let monday = try first(0, under: 50)
        before = CardSheets.laidOut
        h.editor.transact(on: BoardID(owner: CalendarID.day(Week.monday + 3))) { $0.insert(box(CGRect(x: 106, y: 1640, width: 340, height: 76), slot: "21:00-22:00")) }
        _ = pixels(h)
        expectEqual(CardSheets.laidOut, before + 5)
        expect(try first(0, under: 50) < monday, "Monday's 5:00 is higher up")
    },
    test("a short meeting right before another is told apart from it, on a day's card with no room for its title") {
        let desk = CalendarDesk()
        desk.week([0: [desk.meeting("Standup", "09:30-09:45"), desk.meeting("Planning", "10:00-12:00"), desk.meeting("Dinner", "22:00-24:00")]])
        let h = try desk.harness(), frame = try h.frame(of: CalendarID.day(Week.monday)), rep = renderBitmap(h.editor, size: CGSize(width: 1000, height: 800), scale: 4)
        let paper = pixel(rep, at: CGPoint(x: frame.midX, y: frame.maxY - 6), scale: 4)
        /// Where there is paper down the card's middle, from over the first block to under the last.
        let column = stride(from: 20.0, to: frame.height - 6, by: 0.25).map { pixel(rep, at: CGPoint(x: frame.midX, y: frame.minY + $0), scale: 4) == paper }
        var blocks = 0
        for (above, here) in zip(column, column.dropFirst()) where above && !here { blocks += 1 }
        expectEqual(blocks, 3)
    },
    test("a copy of a day somebody pasted shows the hours of its own board") {
        let desk = CalendarDesk()
        desk.week([0: [desk.meeting("Review", "17:00-18:00")]])
        let h = try desk.harness(), copy = ShapeID(), day = CalendarID.day(Week.monday), frame = try h.frame(of: day)
        h.editor.transact("Paste") { $0.insert(ShapeRecord(id: copy, DayCard(frame: frame.offsetBy(dx: frame.width + 20, dy: 0), day: Week.monday))) }
        h.editor.transact(on: BoardID(owner: copy)) { transaction in
            for (y, slot) in [(1327.0, "17:00-18:00"), (1639, "21:00-22:00")] { transaction.insert(box(CGRect(x: 106, y: y, width: 340, height: 76), slot: slot)) }
        }
        /// How far down a card its first block begins.
        @MainActor func first(_ id: ShapeID) throws -> CGFloat {
            let rep = pixels(h), frame = try h.frame(of: id)
            let paper = pixel(rep, at: CGPoint(x: frame.midX, y: frame.maxY - 6))
            return try require(stride(from: 20, to: frame.height - 8, by: 1).first { pixel(rep, at: CGPoint(x: frame.minX + 40, y: frame.minY + $0)) != paper })
        }
        expect(try first(copy) < first(day) - 20, "5:00 is higher up where the hours go on to 10:00")
    },
    test("Return opens a day, Return there a meeting, and going back gives each selected") {
        let desk = CalendarDesk(), card = desk.meeting("Standup", "09:30-10:00")
        desk.week([0: [card]])
        let h = try desk.harness(), day = CalendarID.day(Week.monday)
        h.editor.selectedShapeIDs = [day]
        expect(h.key(.return))
        expectEqual(h.editor.board, BoardID(owner: day))
        h.editor.selectedShapeIDs = [card.id]
        expect(h.key(.return))
        expectEqual(h.editor.board, BoardID(owner: card.id))
        h.editor.goBack()
        expectEqual(h.editor.selectedShapeIDs, [card.id])
        h.editor.goBack()
        expectEqual(h.editor.selectedShapeIDs, [day])
    },
    test("Tab goes through a week a day at a time, and back the same way") {
        let desk = CalendarDesk()
        desk.week([:])
        let w = try desk.window()
        defer { w.window.close() }
        let names = Dictionary(uniqueKeysWithValues: (0..<7).map { (CalendarID.day(Week.monday + $0), DayWords.day(Week.monday + $0)) })
        let walk = w.walk(names)
        walk.press(.tab)
        walk.expectCycle((0..<7).map { "canvas/\(DayWords.day(Week.monday + $0))" }, wraps: .closed, forward: .tab, back: .backTab)
    },
])

@MainActor let meetingPanelTests = Suite("A meeting in the panel", [
    test("it says when, whose calendar, where, everybody and what they answered, and the notes whole; its details say the same") {
        let desk = CalendarDesk(), notes = "How we retry a failed webhook.\n\nRead the proposal first."
        let card = desk.meeting("Webhooks design", "14:00-15:00") { $0.place = "Room 4"; $0.people = people; $0.notes = notes }
        desk.day([card])
        let w = try desk.window()
        defer { w.window.close() }
        w.select(card.id)
        for words in ["Webhooks design", "Mon 28 Dec, 2:00 – 3:00", "Room 4", "Work", notes] { expect(w.words.contains(words), "\(words) in \(w.words)") }
        expectEqual(w.spoken.filter { $0.contains("going") || $0.contains("maybe") }, ["Priya, going, organizer", "Zed, going", "Lena, maybe", "Theo, not going"])
        w.editor.openBoard(of: card.id)
        w.window.settle()
        w.select(try require(w.editor.document.shapes.first).id)
        for words in ["Webhooks design", "Room 4", notes] { expect(w.words.contains(words), "\(words) in \(w.words)") }
    },
    test("a call's link is Join and a page's Open Link, by the button, the menu and the command; anything but a page of the web has none") {
        for (link, name) in [("https://us02web.zoom.us/j/123", "Join"), ("https://meet.google.com/abc", "Join"), ("https://example.com/agenda", "Open Link"),
                             ("https://notzoom.us.example.com/j", "Open Link"), ("file:///etc/hosts", nil), ("ssh://example.com", nil)] as [(String, String?)] {
            let desk = CalendarDesk(), card = desk.meeting("Webhooks design", "14:00-15:00") { $0.link = URL(string: link) }
            desk.day([card])
            let w = try desk.window()
            defer { w.window.close() }
            w.select(card.id)
            for button in ["Join", "Open Link"] { expectEqual(w.button(button) != nil, button == name, "\(button) for \(link)") }
            w.button(name ?? "")?.press()
            w.editor.perform(.openMeetingLink)
            expectEqual(desk.opened.map(\.absoluteString), name == nil ? [] : [link, link])
        }
    },
    test("its menu, by keys, has the way in, and its details' has too; one with no link has it dimmed") {
        let desk = CalendarDesk(), call = desk.meeting("Call", "14:00-15:00") { $0.link = URL(string: "https://zoom.us/j/9") }, bare = desk.meeting("Bare", "15:00-16:00")
        desk.day([call, bare])
        for (id, works) in [(call.id, true), (bare.id, false)] {
            let h = try desk.harness()
            h.editor.selectedShapeIDs = [id]
            expect(h.key(Chord(Key.return, .control)))
            let menu = try require(h.editor.menuToPopUp).menu, item = menu.items.first { $0.title == "Open Meeting Link" }
            expectEqual(item?.isEnabled ?? false, works)
        }
        let h = try desk.harness()
        h.editor.openBoard(of: call.id)
        h.editor.selectedShapeIDs = [try require(h.editor.document.shapes.first).id]
        h.editor.perform(.openMeetingLink)
        expectEqual(desk.opened.map(\.absoluteString), ["https://zoom.us/j/9"])
    },
    test("with nothing known of it, it says its title, time and calendar, and that's all") {
        let desk = CalendarDesk(), card = desk.meeting("Webhooks design", "14:00-15:00", known: false)
        desk.day([card])
        let w = try desk.window()
        defer { w.window.close() }
        w.select(card.id)
        expectEqual(w.words.filter { ["People", "Notes"].contains($0) }, [])
        expect(w.words.contains("Mon 28 Dec, 2:00 – 3:00") && w.words.contains("Work"), "\(w.words)")
        expect(w.button("Join") == nil && w.button("Open Link") == nil)
    },
    test("a day's panel lists its meetings by when they are, and pressing one goes to it") {
        let desk = CalendarDesk(), late = desk.meeting("Planning", "15:00-16:00"), early = desk.meeting("Standup", "09:30-10:00")
        desk.week([0: [late, early]])
        let w = try desk.window()
        defer { w.window.close() }
        w.select(CalendarID.day(Week.monday + 1))
        expect(w.words.contains("No meetings"), "\(w.words)")
        w.select(CalendarID.day(Week.monday))
        // Each by the keyboard in the list, as a Tab to it has it: the first line is the first of the day.
        for (line, id) in [early.id, late.id].enumerated() {
            let table = try require(w.panel.descendants(NSTableView.self).first)
            expectEqual(table.numberOfRows, 2)
            w.window.makeFirstResponder(table)
            w.window.settle()
            for _ in 0..<2 where table.selectedRow != line {
                w.window.press(.down)
                w.window.settle()
            }
            w.window.press(.return)
            w.window.settle()
            expectEqual(w.editor.board, BoardID(owner: CalendarID.day(Week.monday)))
            expectEqual(w.editor.selectedShapeIDs, [id])
            w.editor.goBack()
            w.window.settle()
            w.select(CalendarID.day(Week.monday))
        }
    },
    test("nothing the calendar says of a meeting but its title, times and calendar is ever in the file") {
        let desk = CalendarDesk()
        let card = desk.meeting("Webhooks design", "14:00-15:00") { $0.place = "Room 4"; $0.people = people; $0.notes = "Secret plans"; $0.link = URL(string: "https://zoom.us/j/9") }
        desk.day([card])
        let w = try desk.window()
        defer { w.window.close() }
        let before = w.editor.revision
        w.select(card.id)
        w.editor.openBoard(of: card.id)
        w.window.settle()
        w.editor.goBack()
        w.window.settle()
        expectEqual(w.editor.revision, before + 2, "two boards shown, and nothing written")
        expect(!w.editor.undoHistory.canUndo)
        let kept = String(decoding: try JSONEncoder().encode(w.editor.file.everyBoard.flatMap { w.editor.file[$0].shapes }.map { "\($0)" }), as: UTF8.self)
        for word in ["Room 4", "Priya", "Lena", "Secret", "zoom"] { expect(!kept.contains(word), word) }
    },
])

@MainActor let meetingDetailsTests = Suite("A meeting's details", [
    test("they say the day and time, the place, who's going, maybe and not, and the notes, where each is on the card") {
        let desk = CalendarDesk(), card = desk.meeting("Webhooks design", "14:00-15:00", day: Week.monday) { $0.place = "Room 4"; $0.people = people; $0.notes = "How we retry." }
        desk.day([card])
        let h = try desk.harness()
        h.editor.openBoard(of: card.id)
        let details = try require(h.editor.document.shapes.first)
        let places = try ["Webhooks design", "Room 4", "How we retry"].map { try require(h.place(of: $0, on: details.id), $0) }
        expect(places[0].maxY < places[1].minY && places[1].maxY < places[2].minY, "\(places)")
        for place in places { expect(try h.frame(of: details.id).contains(place)) }
        let said = try require(h.editor.accessibleDescription(of: details.id))
        expectEqual(said.label, "Webhooks design, Meeting Details, 2:00 to 3:00, 4 people")
        expectEqual(said.value, "Room 4. How we retry.. Priya, going. Zed, going. Lena, maybe. Theo, not going")
        expect(h.pill(of: details.id) == nil)
        expectEqual(try h.frame(of: details.id).size, MeetingLayout.details.size)
    },
    test("a few people are one to a row, their names whole; more, or with long notes, two to a row") {
        // Whether the end of a long name is on the card: it's drawn otherwise with a longer one.
        @MainActor func isWhole(_ others: Int, notes: String?) throws -> Bool {
            let drawn = try ["", "berg"].map { end in
                let desk = CalendarDesk(), long = EventPerson(name: "Marguerite Santos-Olivera" + end, answer: .going)
                let card = desk.meeting("Payments sync", "15:00-15:45") { event in
                    event.people = [long] + (0..<others).map { EventPerson(name: "Person \($0)", answer: .going) }
                    event.notes = notes
                }
                desk.day([card])
                let h = try desk.harness()
                h.editor.openBoard(of: card.id)
                return pixels(h)
            }
            return changedPixels(drawn[0], drawn[1], in: CGRect(x: 0, y: 0, width: 1000, height: 800)) > 0
        }
        expect(try isWhole(3, notes: nil))
        expect(try isWhole(3, notes: "Which refunds are still open."))
        expect(try !isWhole(3, notes: String(repeating: "Which refunds are still open. ", count: 20)))
        expect(try !isWhole(20, notes: nil))
    },
    test("a line of the notes that only rules them off takes none of the card's") {
        let desk = CalendarDesk(), card = desk.meeting("Planning", "14:00-15:00") {
            $0.notes = "Weekly sync\n" + String(repeating: "________________\n\n - - - \n=====\n", count: 10) + "- the budget"
        }
        desk.day([card])
        let h = try desk.harness()
        h.editor.openBoard(of: card.id)
        let details = try require(h.editor.document.shapes.first)
        expect(h.shows("Weekly sync", on: details.id) && h.shows("the budget", on: details.id))
    },
    test("notes longer than the card are cut in it, and it's no bigger for them") {
        let desk = CalendarDesk(), card = desk.meeting("Planning", "14:00-15:00") { $0.notes = String(repeating: "All of what we said we'd do. ", count: 60) + "The end." }
        desk.day([card])
        let h = try desk.harness()
        h.editor.openBoard(of: card.id)
        let details = try require(h.editor.document.shapes.first)
        expect(h.shows("what we said", on: details.id))
        expect(!h.shows("The end", on: details.id))
        expectEqual(try h.frame(of: details.id).size, MeetingLayout.details.size)
    },
    test("in a file that's a record they say what it kept, and VoiceOver the same") {
        let desk = CalendarDesk(), card = desk.meeting("Webhooks design", "14:00-15:00", known: false)
        desk.now = Week.at(Week.monday + 30, "09:00")
        desk.day([card])
        let h = try desk.harness()
        h.editor.openBoard(of: card.id)
        let details = try require(h.editor.document.shapes.first), said = try require(h.editor.accessibleDescription(of: details.id))
        expect(h.shows("Webhooks design", on: details.id))
        expectEqual(said.label, "Webhooks design, Meeting Details, 2:00 to 3:00, over")
    },
])
