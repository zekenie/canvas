import AppKit
import Calendars
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import CoreGraphics
import Foundation
import Keyboard
import Scheduling
import Selection
import SlashCommands
import SwiftUI
import TestKit

/// Where a world point is drawn.
@MainActor
private func pixelAt(_ rep: NSBitmapImageRep, _ day: Days, _ world: CGPoint) -> [Int] { pixel(rep, at: day.editor.camera.toView(world)) }

/// Whether anything red is drawn across the lane at a height, past its right end.
@MainActor
private func redLine(_ day: Days, atMinute minute: Int) -> Bool {
    let rep = renderBitmap(day.editor, size: CGSize(width: 1000, height: 900))
    let color = pixelAt(rep, day, CGPoint(x: DayLayout.origin.x + HourScale.lane + 4, y: HourScale.height(ofMinutes: minute)))
    return color[0] > color[1] + 60 && color[0] > color[2] + 60
}

/// The camera put so the world point `origin` is at the view's top left.
@MainActor
private func look(_ day: Days, at origin: CGPoint, zoom: CGFloat) {
    day.editor.camera = Camera(origin: origin, zoom: zoom)
}

@MainActor let hoursTests = Suite("A day's hours", [
    test("A day's board is framed by its hours with nothing on it, room beside them") {
        let day = try Days()
        let lane = CGRect(x: DayLayout.origin.x, y: 8 * HourScale.hour, width: HourScale.lane, height: 10 * HourScale.hour)
        let area = day.editor.boardBounds
        expect(area.contains(lane.insetBy(dx: -60, dy: -10)), "the hours and their labels: \(area)")
        expect(area.maxX - lane.maxX > 300, "room at the side")
        let visible = day.editor.camera.toWorld(day.editor.unobscuredViewport)
        day.editor.perform(.zoomToFit)
        day.harness.wait(1000)
        expect(day.editor.camera.toWorld(day.editor.unobscuredViewport).contains(lane), "fits the hours: \(visible)")
    },
    test("The area reaches as far as what's on the hours, following what is moved there") {
        let day = try Days(meetings: [("Early", "06:30-07:00")])
        expect(day.editor.boardBounds.minY <= 6 * HourScale.hour)
        let id = day.editor.document.shapes[0].id
        day.editor.transact("Gone") { $0.delete([id]) }
        expect(day.editor.boardBounds.minY > 7 * HourScale.hour, "\(day.editor.boardBounds)")
    },
    test("A file of several days frames its days, with room round them, and a day's board its hours") {
        let day = try Days(count: 7)
        let span = day.board.span
        let days = span.days.reduce(CGRect.null) { $0.union(WeekLayout.frame(of: $1, in: span)) }
        let area = day.editor.boardBounds
        expect(area.contains(days.insetBy(dx: -100, dy: -60)), "\(area) round \(days)")
        expect(day.harness.enter(CalendarID.day(Week.monday + 1)))
        expect(day.editor.boardBounds.height > 9 * HourScale.hour)
    },
    test("A meeting's board has no hours") {
        let day = try Days(count: 7, meetings: [("Design", "10:00-11:00")])
        expect(day.harness.enter(CalendarID.day(Week.monday)))
        let meeting = day.editor.document.shapes[0].id
        expect(day.harness.enter(meeting))
        expect(day.editor.boardBounds.isNull)
    },
    test("Lines and labels are drawn at the hours, under the cards, and only what is in view") {
        let day = try Days(meetings: [("Design", "11:00-12:00")])
        look(day, at: CGPoint(x: 0, y: 7.5 * HourScale.hour), zoom: 1)
        let rep = renderBitmap(day.editor, size: CGSize(width: 1000, height: 900))
        let background = pixel(rep, at: CGPoint(x: 900, y: 10))
        let line = CGPoint(x: DayLayout.origin.x + HourScale.lane + 4, y: 9 * HourScale.hour - 0.4)
        expect(pixelAt(rep, day, line) != background, "a line at nine")
        expectEqual(pixelAt(rep, day, CGPoint(x: line.x, y: 9.5 * HourScale.hour)), background)
        expectEqual(pixelAt(rep, day, CGPoint(x: line.x + 60, y: line.y)), background)
        expect(pixelAt(rep, day, CGPoint(x: DayLayout.origin.x + 100, y: 11 * HourScale.hour - 0.4)) != background, "the card covers the line")
        let cards = pixelAt(rep, day, CGPoint(x: DayLayout.origin.x + 200, y: 11.5 * HourScale.hour))
        expectEqual(pixelAt(rep, day, CGPoint(x: DayLayout.origin.x + 200, y: 11 * HourScale.hour + 30)), cards)
    },
    test("Zoomed out the hours thin, and skeletons have no words") {
        let hours = Hours(origin: DayLayout.origin, shown: 8...18)
        let all = CGRect(x: -1000, y: -1000, width: 4000, height: 4000)
        let near = HoursShape(hours, all, zoom: 1)
        expectEqual(near.lines, Array(8...18))
        expectEqual(near.labelled, Array(8...18))
        let farther = HoursShape(hours, all, zoom: 0.3)
        expectEqual(farther.lines, Array(8...18))
        expectEqual(farther.labelled, [8, 10, 12, 14, 16, 18])
        let far = HoursShape(hours, all, zoom: 0.1, skeleton: true)
        expectEqual(far.lines, [8, 10, 12, 14, 16, 18])
        expectEqual(far.labelled, [])
        // Only what's in view.
        expectEqual(HoursShape(hours, CGRect(x: 0, y: 10 * HourScale.hour, width: 500, height: HourScale.hour), zoom: 1).lines, [10, 11])
        expectEqual(HoursShape(hours, CGRect(x: 2000, y: 0, width: 500, height: 2000), zoom: 1).lines, [])
    },
    test("A line at the time now, on today's board, where the time is") {
        let morning = try Days(now: Week.monday, clock: "10:12")
        look(morning, at: CGPoint(x: 0, y: 7.5 * HourScale.hour), zoom: 1)
        expect(redLine(morning, atMinute: 10 * 60 + 12))
        let later = try Days(now: Week.monday, clock: "14:40")
        look(later, at: CGPoint(x: 0, y: 7.5 * HourScale.hour), zoom: 1)
        expect(redLine(later, atMinute: 14 * 60 + 40))
        expect(!redLine(later, atMinute: 10 * 60 + 12))
    },
    test("The line of now is behind a card, so it runs through none of its words, with its dot and its time beside it") {
        let day = try Days(clock: "11:20", meetings: [("Design", "11:00-12:00")])
        look(day, at: CGPoint(x: 0, y: 7.5 * HourScale.hour), zoom: 1)
        let rep = renderBitmap(day.editor, size: CGSize(width: 1000, height: 900)), y = HourScale.height(ofMinutes: 11 * 60 + 20)
        @MainActor func isRed(_ x: CGFloat) -> Bool {
            let color = pixelAt(rep, day, CGPoint(x: DayLayout.origin.x + x, y: y))
            return color[0] > color[1] + 60 && color[0] > color[2] + 60
        }
        for x in stride(from: 4, to: HourScale.lane - 4, by: 7) { expect(!isRed(x), "\(x) along the card") }
        expect(isRed(-8) && isRed(HourScale.lane + 4), "at both sides of it")
    },
    test("No line on another day, past the hours drawn, or once the file's days are over") {
        let other = try Days(count: 7, now: Week.monday + 1, clock: "10:12")
        expect(other.harness.enter(CalendarID.day(Week.monday)))
        look(other, at: CGPoint(x: 0, y: 7.5 * HourScale.hour), zoom: 1)
        expect(!redLine(other, atMinute: 10 * 60 + 12))
        let night = try Days(now: Week.monday, clock: "05:00")
        look(night, at: CGPoint(x: 0, y: 4 * HourScale.hour), zoom: 1)
        expect(!redLine(night, atMinute: 5 * 60))
        let over = try Days(now: Week.monday, clock: "10:12", heard: Week.at(Week.monday + 1, "09:00"))
        look(over, at: CGPoint(x: 0, y: 7.5 * HourScale.hour), zoom: 1)
        expect(!redLine(over, atMinute: 10 * 60 + 12))
    },
    test("A day's board shown says its day") {
        let day = try Days(count: 7)
        day.harness.enter(CalendarID.day(Week.monday + 1))
        expectEqual(day.editor.announcements.last, "Tue 29 Dec")
    },
])

/// The hours drawn, as lists to read.
@MainActor
private func HoursShape(_ hours: Hours, _ visible: CGRect, zoom: CGFloat, skeleton: Bool = false) -> (lines: [Int], labelled: [Int]) {
    let furniture = HoursFurniture.of(hours, visible: visible, zoom: zoom, skeleton: skeleton)
    return (furniture.lines.map(\.hour), furniture.lines.filter(\.labelled).map(\.hour))
}

@MainActor let todayTests = Suite("Today", [
    test("Today goes from anywhere to today's card on the root, selected and in view, and again into it") {
        let day = try Days(count: 14, now: Week.monday + 2, clock: "09:00")
        day.editor.viewportDidResize(to: CGSize(width: 1000, height: 900))
        let wednesday = CalendarID.day(Week.monday + 2)
        day.harness.enter(CalendarID.day(Week.monday + 8))
        day.editor.perform(.today)
        day.harness.wait(1000)
        expect(day.editor.board.isRoot)
        expectEqual(day.editor.selectedShapeIDs, [wednesday])
        expect(day.editor.camera.toWorld(day.editor.unobscuredViewport).contains(day.editor.document[wednesday]!.typed(as: DayCard.self)!.props.frame))
        day.editor.perform(.today)
        expectEqual(day.editor.board, BoardID(owner: wednesday))
    },
    test("Scrolled away from today's card, Today brings it back and does not open it") {
        let day = try Days(count: 14, now: Week.monday + 2, clock: "09:00")
        let wednesday = CalendarID.day(Week.monday + 2)
        day.editor.perform(.today)
        day.harness.wait(1000)
        day.editor.camera.origin.x += 5000
        day.editor.perform(.today)
        day.harness.wait(1000)
        expect(day.editor.board.isRoot)
        expect(day.editor.camera.toWorld(day.editor.unobscuredViewport).contains(day.editor.document[wednesday]!.typed(as: DayCard.self)!.props.frame))
    },
    test("Today is ⌘T, and in the command bar as /today") {
        let day = try Days(count: 7, now: Week.monday + 3, clock: "09:00")
        expectEqual(day.editor.registry.shortcut(forCommand: .today)?.chord, KeyChord("t", .command))
        expect(day.editor.service(SlashCommandState.self)?.command(named: "today", for: .everything([])) != nil)
        expectEqual(day.editor.registry.title(of: .today), "Today")
    },
    test("There is no Today in a file of one day, of days past or to come, or with no calendar's days") {
        for (count, offset) in [(1, 0), (7, 7), (7, -1)] {
            let day = try Days(count: count, now: Week.monday + offset, clock: "09:00")
            expect(!day.editor.canPerform(.today), "\(count) days, today \(offset) after the first")
            expect(day.editor.service(SlashCommandState.self)?.command(named: "today", for: .everything([])) == nil)
        }
        let during = try Days(count: 7, now: Week.monday + 6, clock: "23:00")
        expect(during.editor.canPerform(.today))
    },
])

@MainActor
private func hosted(_ day: Days) -> (NSWindow, NSHostingView<AnyView>) {
    let overlay = day.editor.registry.hostOverlays.map { $0.view(for: day.editor, onExit: {}) }
    let view = NSHostingView(rootView: AnyView(ZStack { ForEach(overlay.indices, id: \.self) { overlay[$0] } }.frame(width: 600, height: 300)))
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    window.settle()
    return (window, view)
}

@MainActor let noticeTests = Suite("Calendar access", [
    test("Refused, the file's days say so, with a way in by the menu too") {
        let day = try Days(count: 7, meetings: [("Design", "10:00-11:00")], access: .refused)
        expect(day.editor.canPerform(.calendarAccess))
        day.harness.enter(CalendarID.day(Week.monday))
        expect(day.editor.canPerform(.calendarAccess))
        day.harness.enter(day.editor.document.shapes[0].id)
        expect(!day.editor.canPerform(.calendarAccess), "a meeting's board is no day")
    },
    test("Allowed, or with the days over, nothing is said") {
        expect(!(try Days(access: .allowed)).editor.canPerform(.calendarAccess))
        // Heard from after its last day, so a record, which follows nothing.
        let over = try Days(now: Week.monday + 1, heard: Week.at(Week.monday + 1, "09:00"), access: .refused)
        expect(!over.editor.canPerform(.calendarAccess))
    },
    test("The notice is a button Tab reaches, and VoiceOver can name") {
        let day = try Days(access: .refused)
        let (window, view) = hosted(day)
        defer { window.close() }
        let names = view.controls(.button).map(\.label)
        expectEqual(names, ["System Settings…"])
        let walk = KeyWalk(window, editor: day.editor, settle: .runLoop)
        walk.press(.tab)
        if walk.keyboardNavigation { expect(walk.focus.id != "window/", "Tab found nothing: \(walk.trace)") }
    },
    test("No notice where it's allowed") {
        let day = try Days(access: .allowed)
        let (window, view) = hosted(day)
        defer { window.close() }
        expectEqual(view.controls(.button).count, 0)
    },
])
